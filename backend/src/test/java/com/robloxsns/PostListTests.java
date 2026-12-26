package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.util.List;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class PostListTests {

	private static final long VIEWER = 5_000_000_000L;

	private static final long AUTHOR = 5_000_000_001L;

	private static final long OTHER = 5_000_000_002L;

	private static final long STRANGER = 5_000_000_003L;

	private static final String PROFILE = "/api/users/minsu_.01?";

	private static final String FEED = "/api/posts?tab=FOLLOWING&";

	private static final String ALL = "/api/posts?tab=ALL&";

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private long topicId;

	@BeforeEach
	void resetUsers() {
		jdbc.update("DELETE FROM users");
		jdbc.update("DELETE FROM daily_topics");
		topicId = insertTopic(LocalDate.of(2025, 12, 23));
		insertUser(VIEWER, "viewer");
		insertUser(AUTHOR, "minsu_.01");
		insertUser(OTHER, "other");
		insertUser(STRANGER, "stranger");
	}

	@AfterEach
	void deleteUsersAndTopics() {
		jdbc.update("DELETE FROM users");
		jdbc.update("DELETE FROM daily_topics");
	}

	@Test
	void returnsProfileWithStatsForEachViewer() throws Exception {
		jdbc.update("UPDATE users SET bio = '코디 기록장' WHERE roblox_user_id = ?", AUTHOR);
		follow(VIEWER, AUTHOR);
		follow(OTHER, AUTHOR);
		follow(AUTHOR, STRANGER);
		long card = insertPost(AUTHOR, false);
		insertPost(AUTHOR, true);
		insertPost(OTHER, false);
		String expected = """
				{"userId": %d, "handle": "minsu_.01", "bio": "코디 기록장", "border": null, "postCount": 1, "followerCount": 2,
				"followingCount": 1, "isFollowing": %s, "posts": [{"id": %d, "authorId": %d,
				"authorHandle": "minsu_.01", "type": "TEXT_CARD", "outfit": null, "bgPreset": "MINT", "caption": "글",
				"topicId": %d, "likeCount": 3, "commentCount": 2, "createdAt": 1766448000}], "nextCursor": null}""";

		list(VIEWER, PROFILE).andExpect(status().isOk())
			.andExpect(content().json(expected.formatted(AUTHOR, true, card, AUTHOR, topicId), JsonCompareMode.STRICT));
		list(STRANGER, PROFILE).andExpect(status().isOk())
			.andExpect(content().json(expected.formatted(AUTHOR, false, card, AUTHOR, topicId), JsonCompareMode.STRICT));
	}

	@Test
	void readsEveryPostOnceAcrossTwoPages() throws Exception {
		follow(VIEWER, AUTHOR);
		long first = insertPost(AUTHOR, false);
		long second = insertPost(AUTHOR, false);
		insertPost(AUTHOR, true);
		insertPost(STRANGER, false);
		long third = insertPost(AUTHOR, false);
		long fourth = insertPost(AUTHOR, false);

		for (String path : List.of(PROFILE, FEED)) {
			expectPage(list(VIEWER, path + "limit=2"), List.of(fourth, third), third);
			expectPage(list(VIEWER, path + "limit=2&cursor=" + third), List.of(second, first), null);
		}
	}

	@Test
	void usesDefaultLimitOfEachList() throws Exception {
		follow(VIEWER, AUTHOR);
		for (int i = 0; i < 13; i++) {
			insertPost(AUTHOR, false);
		}

		list(VIEWER, PROFILE).andExpect(jsonPath("$.posts.length()").value(12));
		list(VIEWER, FEED).andExpect(jsonPath("$.posts.length()").value(10));
	}

	@Test
	void rejectsUnknownHandleAndInvalidPaging() throws Exception {
		expectError(list(VIEWER, "/api/users/nobody"), 404, "NOT_FOUND");
		for (String path : List.of(PROFILE, FEED, "/api/users/nobody?")) {
			for (String invalid : List.of("limit=0", "limit=51", "cursor=0", "cursor=-1")) {
				expectError(list(VIEWER, path + invalid), 400, "INVALID_REQUEST");
			}
		}
		for (String path : List.of(PROFILE, FEED)) {
			list(VIEWER, path + "limit=1&cursor=1").andExpect(status().isOk());
			list(VIEWER, path + "limit=50").andExpect(status().isOk());
		}
	}

	@Test
	void showsOnlyVisiblePostsOfFollowedUsersInFeed() throws Exception {
		follow(VIEWER, AUTHOR);
		follow(VIEWER, OTHER);
		follow(STRANGER, VIEWER);
		long fromAuthor = insertPost(AUTHOR, false);
		insertPost(VIEWER, false);
		insertPost(STRANGER, false);
		insertPost(AUTHOR, true);
		long fromOther = insertPost(OTHER, false);

		expectPage(list(VIEWER, FEED), List.of(fromOther, fromAuthor), null);
		expectPage(list(VIEWER, FEED + "topicId=999"), List.of(fromOther, fromAuthor), null);
		expectPage(list(AUTHOR, FEED), List.of(), null);
	}

	@Test
	void hidesBlockedUsersInBothDirectionsFromFeed() throws Exception {
		follow(VIEWER, AUTHOR);
		follow(VIEWER, OTHER);
		follow(VIEWER, STRANGER);
		insertPost(AUTHOR, false);
		insertPost(OTHER, false);
		long visible = insertPost(STRANGER, false);
		block(VIEWER, AUTHOR);
		block(OTHER, VIEWER);
		block(AUTHOR, STRANGER);

		expectPage(list(VIEWER, FEED), List.of(visible), null);
	}

	@Test
	void returnsOutfitAsJsonObject() throws Exception {
		follow(VIEWER, AUTHOR);
		String outfit = """
				{"scales": {"BodyTypeScale": 0.3}, "accessories": [{"assetId": 5000000000, "order": null}]}""";
		jdbc.update("INSERT INTO posts (author_id, post_type, outfit_data) VALUES (?, 'OUTFIT', ?::jsonb)", AUTHOR,
				outfit);

		for (String path : List.of(PROFILE, FEED)) {
			list(VIEWER, path).andExpect(status().isOk())
				.andExpect(content().json("""
						{"posts": [{"type": "OUTFIT", "outfit": %s, "bgPreset": null, "caption": null, "topicId": null}]}
						""".formatted(outfit)));
		}
	}

	@Test
	void readsVisiblePostsOfEveryUserOnceInAllFeed() throws Exception {
		long first = insertPost(AUTHOR, false);
		long second = insertPost(OTHER, false);
		insertPost(AUTHOR, true);
		long third = insertPost(STRANGER, false);
		long fourth = insertPost(VIEWER, false);

		expectPage(list(VIEWER, ALL + "limit=2"), List.of(fourth, third), third);
		expectPage(list(VIEWER, ALL + "limit=2&cursor=" + third), List.of(second, first), null);
	}

	@Test
	void continuesAllFeedAfterNewPostArrives() throws Exception {
		long first = insertPost(AUTHOR, false);
		long second = insertPost(AUTHOR, false);
		long third = insertPost(AUTHOR, false);
		expectPage(list(VIEWER, ALL + "limit=2"), List.of(third, second), second);

		insertPost(OTHER, false);

		expectPage(list(VIEWER, ALL + "limit=2&cursor=" + second), List.of(first), null);
	}

	@Test
	void returnsSameAllFeedToEveryViewer() throws Exception {
		long post = insertPost(AUTHOR, false);
		block(VIEWER, AUTHOR);
		block(AUTHOR, OTHER);
		String expected = """
				{"posts": [{"id": %d, "authorId": %d, "authorHandle": "minsu_.01", "type": "TEXT_CARD",
				"outfit": null, "bgPreset": "MINT", "caption": "글", "topicId": %d, "likeCount": 3, "commentCount": 2,
				"createdAt": 1766448000}], "nextCursor": null}""".formatted(post, AUTHOR, topicId);

		for (long viewer : List.of(VIEWER, OTHER, STRANGER)) {
			list(viewer, ALL).andExpect(status().isOk())
				.andExpect(content().json(expected, JsonCompareMode.STRICT));
		}
	}

	@Test
	void returnsOnlyPostsOfRequestedTopic() throws Exception {
		long first = insertPost(AUTHOR, false);
		long second = insertPost(OTHER, false);
		insertPost(AUTHOR, true);
		long otherTopic = insertPost(AUTHOR, false);
		long withoutTopic = insertPost(AUTHOR, false);
		long third = insertPost(AUTHOR, false);
		jdbc.update("UPDATE posts SET topic_id = ? WHERE id = ?", insertTopic(LocalDate.of(2025, 12, 24)),
				otherTopic);
		jdbc.update("UPDATE posts SET topic_id = NULL WHERE id = ?", withoutTopic);

		expectPage(list(VIEWER, ALL + "topicId=" + topicId + "&limit=2"), List.of(third, second), second);
		expectPage(list(VIEWER, ALL + "topicId=" + topicId + "&limit=2&cursor=" + second), List.of(first), null);
		expectPage(list(VIEWER, ALL + "topicId=999"), List.of(), null);
	}

	@Test
	void usesDefaultLimitAndRejectsInvalidParametersInAllFeed() throws Exception {
		for (int i = 0; i < 11; i++) {
			insertPost(AUTHOR, false);
		}

		list(VIEWER, ALL).andExpect(jsonPath("$.posts.length()").value(10));
		list(VIEWER, ALL + "limit=50").andExpect(jsonPath("$.posts.length()").value(11));
		for (String invalid : List.of("limit=0", "limit=51", "cursor=0", "cursor=-1", "topicId=abc")) {
			expectError(list(VIEWER, ALL + invalid), 400, "INVALID_REQUEST");
		}
	}

	@Test
	void returnsLatestVisiblePostId() throws Exception {
		String path = "/api/posts/latest-id?tab=ALL";
		list(VIEWER, path).andExpect(status().isOk())
			.andExpect(content().json("{\"latestId\": null}", JsonCompareMode.STRICT));

		insertPost(AUTHOR, false);
		long latest = insertPost(OTHER, false);
		insertPost(AUTHOR, true);

		list(VIEWER, path).andExpect(status().isOk())
			.andExpect(content().json("{\"latestId\": %d}".formatted(latest), JsonCompareMode.STRICT));
	}

	private void expectPage(ResultActions result, List<Long> postIds, Long nextCursor) throws Exception {
		result.andExpect(status().isOk()).andExpect(jsonPath("$.posts.length()").value(postIds.size()));
		for (int i = 0; i < postIds.size(); i++) {
			result.andExpect(jsonPath("$.posts[" + i + "].id").value(postIds.get(i)));
		}
		assertThat(result.andReturn().getResponse().getContentAsString()).contains("\"nextCursor\":" + nextCursor);
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private ResultActions list(long viewerId, String path) throws Exception {
		return mvc.perform(get(path).header("X-Server-Secret", serverSecret).header("X-Roblox-User-Id", viewerId));
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, 'user', ?)", id, handle);
	}

	private long insertTopic(LocalDate date) {
		return jdbc.queryForObject("INSERT INTO daily_topics (topic_date, title) VALUES (?, '주제') RETURNING id",
				Long.class, date);
	}

	private long insertPost(long authorId, boolean hidden) {
		return jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption, topic_id, like_count, comment_count,
				    is_hidden, created_at)
				VALUES (?, 'TEXT_CARD', 'MINT', '글', ?, 3, 2, ?, to_timestamp(1766448000)) RETURNING id
				""", Long.class, authorId, topicId, hidden);
	}

	private void follow(long followerId, long followingId) {
		jdbc.update("INSERT INTO follows (follower_id, following_id) VALUES (?, ?)", followerId, followingId);
	}

	private void block(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

}
