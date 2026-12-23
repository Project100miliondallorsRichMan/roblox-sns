package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.Collections;
import java.util.List;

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
class LikeApiTests {

	private static final long AUTHOR_ID = 5_000_000_000L;

	private static final long USER_ID = 5_000_000_001L;

	private static final long OTHER_ID = 5_000_000_002L;

	private static final long UNKNOWN_ID = 5_000_000_003L;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private long postId;

	@BeforeEach
	void createUsersAndPost() {
		jdbc.update("DELETE FROM users");
		for (long id : List.of(AUTHOR_ID, USER_ID, OTHER_ID)) {
			jdbc.update("INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, 'user')", id);
		}
		postId = insertPost();
	}

	@Test
	void savesOneRowWhenLikedTwice() throws Exception {
		apply(like(USER_ID, postId, true));
		apply(like(USER_ID, postId, true));

		expectLikes(postId, USER_ID);
	}

	@Test
	void removesLikeWhenCanceledTwice() throws Exception {
		apply(like(USER_ID, postId, true), like(OTHER_ID, postId, true));
		expectLikes(postId, USER_ID, OTHER_ID);

		apply(like(USER_ID, postId, false), like(OTHER_ID, postId, false));
		apply(like(USER_ID, postId, false), like(OTHER_ID, postId, false));

		expectLikes(postId);
	}

	@Test
	void appliesOnlyLastChangeOfSameUserAndPost() throws Exception {
		apply(like(USER_ID, postId, true), like(OTHER_ID, postId, false), like(USER_ID, postId, false),
				like(OTHER_ID, postId, true));
		expectLikes(postId, OTHER_ID);

		apply(like(OTHER_ID, postId, true), like(OTHER_ID, postId, false));
		expectLikes(postId);
	}

	@Test
	void savesRestWhenPostOrUserIsUnknown() throws Exception {
		long otherPostId = insertPost();

		apply(like(USER_ID, postId, true), like(USER_ID, Long.MAX_VALUE, true), like(UNKNOWN_ID, postId, true),
				like(USER_ID, otherPostId, true));

		expectLikes(postId, USER_ID);
		expectLikes(otherPostId, USER_ID);
	}

	@Test
	void skipsSuspendedUser() throws Exception {
		apply(like(USER_ID, postId, true));
		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id IN (?, ?)", USER_ID, OTHER_ID);

		apply(like(USER_ID, postId, false), like(OTHER_ID, postId, true));

		expectLikes(postId, USER_ID);
	}

	@Test
	void skipsBlocksInBothDirections() throws Exception {
		apply(like(USER_ID, postId, true));
		insertBlock(USER_ID, AUTHOR_ID);
		insertBlock(AUTHOR_ID, OTHER_ID);
		apply(like(USER_ID, postId, false), like(OTHER_ID, postId, true));
		expectLikes(postId, USER_ID);

		jdbc.update("DELETE FROM user_blocks");
		insertBlock(AUTHOR_ID, USER_ID);
		insertBlock(OTHER_ID, AUTHOR_ID);
		apply(like(USER_ID, postId, false), like(OTHER_ID, postId, true));
		expectLikes(postId, USER_ID);
	}

	@Test
	void returnsOnlyLikedItems() throws Exception {
		long otherPostId = insertPost();
		apply(like(USER_ID, postId, true), like(OTHER_ID, otherPostId, true));

		String items = String.join(",", key(USER_ID, postId), key(USER_ID, otherPostId), key(OTHER_ID, postId),
				key(OTHER_ID, otherPostId), key(UNKNOWN_ID, postId));
		request("status", "{\"items\": [%s]}".formatted(items)).andExpect(status().isOk())
			.andExpect(content().json("{\"liked\": [%s, %s]}".formatted(key(USER_ID, postId),
					key(OTHER_ID, otherPostId)), JsonCompareMode.LENIENT));
	}

	@Test
	void acceptsEmptyListAndUpTo1000Items() throws Exception {
		apply();
		request("status", "{\"items\": []}").andExpect(status().isOk())
			.andExpect(content().json("{\"liked\": []}", JsonCompareMode.STRICT));

		request("batch", repeated("likes", like(USER_ID, postId, true), 1000)).andExpect(status().isOk());
		request("status", repeated("items", key(USER_ID, postId), 1000)).andExpect(status().isOk());
	}

	@Test
	void rejectsTooManyItemsAndMalformedBody() throws Exception {
		expectInvalidRequest("batch", repeated("likes", like(USER_ID, postId, true), 1001));
		expectInvalidRequest("status", repeated("items", key(USER_ID, postId), 1001));
		for (String body : List.of("{}", "{\"likes\": null}", "{\"likes\": [null]}", "{\"likes\": [{}]}",
				"{\"likes\": [%s]}".formatted(key(USER_ID, postId)), "{\"likes\": [{\"userId\": 1, \"liked\": true}]}",
				"{\"likes\": [{\"postId\": 1, \"liked\": true}]}", "{\"likes\": ")) {
			expectInvalidRequest("batch", body);
		}
		for (String body : List.of("{}", "{\"items\": null}", "{\"items\": [null]}", "{\"items\": [{\"userId\": 1}]}",
				"{\"items\": [{\"postId\": 1}]}", "{\"items\": ")) {
			expectInvalidRequest("status", body);
		}
		expectLikes(postId);
	}

	private void apply(String... likes) throws Exception {
		request("batch", "{\"likes\": [%s]}".formatted(String.join(",", likes))).andExpect(status().isOk())
			.andExpect(content().json("{}", JsonCompareMode.STRICT));
	}

	private void expectInvalidRequest(String path, String body) throws Exception {
		request(path, body).andExpect(status().isBadRequest())
			.andExpect(content().json("{\"code\": \"INVALID_REQUEST\"}", JsonCompareMode.STRICT));
	}

	private void expectLikes(long postId, Long... userIds) {
		assertThat(jdbc.queryForList("SELECT user_id FROM post_likes WHERE post_id = ?", Long.class, postId))
			.containsExactlyInAnyOrder(userIds);
		assertThat(jdbc.queryForObject("SELECT like_count FROM posts WHERE id = ?", Integer.class, postId))
			.isEqualTo(userIds.length);
	}

	private ResultActions request(String path, String body) throws Exception {
		return mvc.perform(post("/api/likes/" + path).header("X-Server-Secret", serverSecret)
			.contentType(MediaType.APPLICATION_JSON)
			.content(body));
	}

	private String like(long userId, long postId, boolean liked) {
		return "{\"userId\": %d, \"postId\": %d, \"liked\": %b}".formatted(userId, postId, liked);
	}

	private String key(long userId, long postId) {
		return "{\"userId\": %d, \"postId\": %d}".formatted(userId, postId);
	}

	private String repeated(String name, String item, int count) {
		return "{\"%s\": [%s]}".formatted(name, String.join(",", Collections.nCopies(count, item)));
	}

	private long insertPost() {
		return jdbc.queryForObject(
				"INSERT INTO posts (author_id, post_type, outfit_data) VALUES (?, 'OUTFIT', '{}') RETURNING id",
				Long.class, AUTHOR_ID);
	}

	private void insertBlock(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

}
