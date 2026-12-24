package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.stream.LongStream;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class NotificationApiTests {

	private static final long USER = 5_000_000_000L;

	private static final long ACTOR = 5_000_000_001L;

	private static final long OTHER = 5_000_000_002L;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private long postId;

	@BeforeEach
	void resetUsersAndPost() {
		deleteUsers();
		insertUser(USER, "minsu_01");
		insertUser(ACTOR, "actor");
		insertUser(OTHER, "other");
		postId = insertPost("오늘은 초록");
	}

	@AfterEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void readsOwnNotificationsFromNewestAcrossPages() throws Exception {
		long like = insert(USER, ACTOR, "LIKE", postId);
		long outfitComment = insert(USER, ACTOR, "COMMENT", insertPost(null));
		insert(OTHER, ACTOR, "FOLLOW", null);
		long follow = insert(USER, OTHER, "FOLLOW", null);

		expectPage(find("limit=2"), List.of(follow, outfitComment), outfitComment);
		find("cursor=" + outfitComment).andExpect(content().json("""
				{"notifications": [{"id": %d, "type": "LIKE", "actorId": %d, "actorHandle": "actor", "postId": %d,
				"postCaption": "오늘은 초록", "read": false, "createdAt": 1766448000}], "nextCursor": null}
				""".formatted(like, ACTOR, postId), JsonCompareMode.STRICT));
		String body = find("").andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
		assertThat(body).contains("\"postId\":null,\"postCaption\":null").containsOnlyOnce("오늘은 초록");
	}

	@Test
	void skipsBlockedActorsMissingHandlesAndHiddenPostsWithoutBreakingPages() throws Exception {
		long hiddenPostId = insertPost("숨긴 글");
		long first = insert(USER, ACTOR, "FOLLOW", null);
		long onHiddenPost = insert(USER, ACTOR, "COMMENT", hiddenPostId);
		long fromOther = insert(USER, OTHER, "COMMENT", postId);
		long last = insert(USER, ACTOR, "LIKE", postId);
		jdbc.update("UPDATE posts SET is_hidden = true WHERE id = ?", hiddenPostId);

		for (List<Long> block : List.of(List.of(USER, OTHER), List.of(OTHER, USER))) {
			jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", block.get(0), block.get(1));
			expectPage(find("limit=1"), List.of(last), last);
			expectPage(find("limit=1&cursor=" + last), List.of(first), null);
			jdbc.update("DELETE FROM user_blocks");
		}
		jdbc.update("UPDATE users SET handle = NULL WHERE roblox_user_id = ?", OTHER);
		expectPage(find(""), List.of(last, first), null);

		jdbc.update("UPDATE users SET handle = 'other' WHERE roblox_user_id = ?", OTHER);
		jdbc.update("UPDATE posts SET is_hidden = false");
		expectPage(find(""), List.of(last, fromOther, onHiddenPost, first), null);
	}

	@Test
	void marksOnlyOwnNotificationsUpToLastId() throws Exception {
		insert(USER, ACTOR, "LIKE", postId);
		insert(OTHER, ACTOR, "FOLLOW", null);
		long second = insert(USER, ACTOR, "COMMENT", postId);
		insert(USER, ACTOR, "COMMENT", postId);
		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id = ?", USER);

		markRead(USER, second).andExpect(status().isOk()).andExpect(content().json("{}", JsonCompareMode.STRICT));
		List<Object> firstReadAt = findReadAt();
		markRead(USER, second).andExpect(status().isOk());

		assertThat(findReadAt()).isEqualTo(firstReadAt);
		find("").andExpect(jsonPath("$.notifications[0].read").value(false))
			.andExpect(jsonPath("$.notifications[1].read").value(true))
			.andExpect(jsonPath("$.notifications[2].read").value(true));
		assertThat(jdbc.queryForObject("SELECT count(*) FROM notifications WHERE read_at IS NULL", Long.class))
			.isEqualTo(2);
	}

	@Test
	void rejectsInvalidRequestBeforeUnknownUser() throws Exception {
		for (int i = 0; i < 21; i++) {
			insert(USER, ACTOR, "COMMENT", postId);
		}
		find("").andExpect(jsonPath("$.notifications.length()").value(20));
		find("limit=50").andExpect(jsonPath("$.notifications.length()").value(21));
		jdbc.update("DELETE FROM users WHERE roblox_user_id = ?", USER);

		for (String invalid : List.of("limit=0", "limit=51", "cursor=0", "cursor=-1", "cursor=a")) {
			expectError(find(invalid), 400, "INVALID_REQUEST");
		}
		for (Object invalid : new Object[] { null, 0, -1, "\"a\"" }) {
			expectError(markRead(USER, invalid), 400, "INVALID_REQUEST");
		}
		expectError(find(""), 404, "USER_NOT_FOUND");
		expectError(markRead(USER, 1), 404, "USER_NOT_FOUND");
	}

	@Test
	void findsOnlyRequestedUsersWithUnreadNotifications() throws Exception {
		insert(USER, ACTOR, "LIKE", postId);
		long last = insert(USER, ACTOR, "COMMENT", postId);
		insert(OTHER, ACTOR, "FOLLOW", null);

		expectUnread(List.of(USER, ACTOR), USER);
		expectUnread(List.of(USER, OTHER, ACTOR), USER, OTHER);
		markRead(USER, last);
		expectUnread(List.of(USER, OTHER, ACTOR), OTHER);
		expectUnread(List.of(USER));
	}

	@Test
	void ignoresUnreadNotificationsMissingFromTheList() throws Exception {
		long hiddenPostId = insertPost("숨긴 글");
		insert(USER, ACTOR, "COMMENT", hiddenPostId);
		insert(USER, OTHER, "FOLLOW", null);
		jdbc.update("UPDATE posts SET is_hidden = true WHERE id = ?", hiddenPostId);

		for (List<Long> block : List.of(List.of(USER, OTHER), List.of(OTHER, USER))) {
			jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", block.get(0), block.get(1));
			expectUnread(List.of(USER));
			jdbc.update("DELETE FROM user_blocks");
		}
		expectUnread(List.of(USER), USER);
		jdbc.update("UPDATE users SET handle = NULL WHERE roblox_user_id = ?", OTHER);
		expectUnread(List.of(USER));
	}

	@Test
	void rejectsInvalidUnreadRequests() throws Exception {
		expectUnread(LongStream.rangeClosed(1, 100).boxed().toList());
		String tooMany = LongStream.rangeClosed(1, 101).boxed().toList().toString();
		for (String invalid : List.of("null", "[]", "[null]", "[\"a\"]", tooMany)) {
			expectError(findUnread(invalid), 400, "INVALID_REQUEST");
		}
	}

	private void expectUnread(List<Long> userIds, Long... expected) throws Exception {
		findUnread(userIds.toString()).andExpect(status().isOk())
			.andExpect(content().json("{\"userIds\": %s}".formatted(List.of(expected)), JsonCompareMode.LENIENT))
			.andExpect(jsonPath("$.userIds.length()").value(expected.length));
	}

	private ResultActions findUnread(String userIds) throws Exception {
		return mvc.perform(post("/api/notifications/unread").header("X-Server-Secret", serverSecret)
			.contentType(MediaType.APPLICATION_JSON)
			.content("{\"userIds\": " + userIds + "}"));
	}

	private void expectPage(ResultActions result, List<Long> ids, Long nextCursor) throws Exception {
		result.andExpect(status().isOk()).andExpect(jsonPath("$.notifications.length()").value(ids.size()));
		for (int i = 0; i < ids.size(); i++) {
			result.andExpect(jsonPath("$.notifications[" + i + "].id").value(ids.get(i)));
		}
		assertThat(result.andReturn().getResponse().getContentAsString()).contains("\"nextCursor\":" + nextCursor);
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private ResultActions find(String query) throws Exception {
		return mvc.perform(get("/api/notifications?" + query).header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", USER));
	}

	private ResultActions markRead(long userId, Object lastId) throws Exception {
		return mvc.perform(post("/api/notifications/read").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", userId)
			.contentType(MediaType.APPLICATION_JSON)
			.content("{\"lastId\": " + lastId + "}"));
	}

	private List<Object> findReadAt() {
		return jdbc.queryForList("SELECT read_at FROM notifications ORDER BY id", Object.class);
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, 'user', ?)", id, handle);
	}

	private long insertPost(String caption) {
		return jdbc.queryForObject(
				"INSERT INTO posts (author_id, post_type, outfit_data, caption) VALUES (?, 'OUTFIT', '{}', ?) RETURNING id",
				Long.class, USER, caption);
	}

	private long insert(long recipientId, long actorId, String type, Long postId) {
		return jdbc.queryForObject("""
				INSERT INTO notifications (recipient_id, actor_id, type, post_id, created_at)
				VALUES (?, ?, ?, ?, to_timestamp(1766448000)) RETURNING id
				""", Long.class, recipientId, actorId, type, postId);
	}

}
