package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Base64;
import java.util.List;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class ErasureWebhookTests {

	private static final long ERASED = 5_000_000_000L;

	private static final long OTHER = 5_000_000_001L;

	private static final long THIRD = 5_000_000_002L;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${ERASURE_WEBHOOK_SECRET}")
	private String secret;

	private long erasedPostId;

	private long otherPostId;

	@BeforeEach
	void resetData() {
		deleteData();
		for (long id : List.of(ERASED, OTHER, THIRD)) {
			jdbc.update("INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, 'user')", id);
		}
		erasedPostId = insertPost(ERASED);
		otherPostId = insertPost(OTHER);
	}

	@AfterEach
	void deleteData() {
		jdbc.update("DELETE FROM reports");
		jdbc.update("DELETE FROM users");
	}

	@Test
	void rejectsMissingWrongOrExpiredSignature() throws Exception {
		String body = erasure(ERASED);
		long now = Instant.now().getEpochSecond();
		String valid = sign(now, body);

		expectUnauthorized(request(body));
		for (String signature : List.of("", "t=" + now, "t=" + now + ",v1=", "t=" + now + ",v1=wrong",
				valid.replace("t=" + now, "t=" + (now - 1)), sign(now, body + " "), sign(now - 700, body),
				sign(now + 700, body))) {
			expectUnauthorized(request(body).header("roblox-signature", signature));
		}
		assertThat(count("users")).isEqualTo(3);

		send(now - 500, body).andExpect(status().isOk());
		assertThat(count("users")).isEqualTo(2);
	}

	@Test
	void deletesEverythingOfUserAndKeepsOthers() throws Exception {
		long commentOnErasedPost = insertComment(erasedPostId, OTHER, false);
		long commentOfErased = insertComment(otherPostId, ERASED, false);
		long keptComment = insertComment(otherPostId, THIRD, false);
		insertLike(erasedPostId, OTHER);
		insertLike(otherPostId, ERASED);
		insertLike(otherPostId, THIRD);
		for (String table : List.of("follows (follower_id, following_id)", "user_blocks (blocker_id, blocked_id)")) {
			for (List<Long> pair : List.of(List.of(ERASED, OTHER), List.of(OTHER, ERASED), List.of(OTHER, THIRD))) {
				jdbc.update("INSERT INTO " + table + " VALUES (?, ?)", pair.get(0), pair.get(1));
			}
		}
		insertNotification(ERASED, OTHER, erasedPostId);
		insertNotification(OTHER, ERASED, otherPostId);
		insertNotification(OTHER, THIRD, otherPostId);
		insertReport(ERASED, "POST", otherPostId);
		insertReport(THIRD, "USER", ERASED);
		insertReport(THIRD, "POST", erasedPostId);
		insertReport(THIRD, "COMMENT", commentOnErasedPost);
		insertReport(THIRD, "COMMENT", commentOfErased);
		insertReport(THIRD, "COMMENT", keptComment);
		insertReport(THIRD, "POST", otherPostId);

		send(erasure(ERASED)).andExpect(status().isOk()).andExpect(content().json("{}", JsonCompareMode.STRICT));

		assertThat(jdbc.queryForList("SELECT roblox_user_id FROM users", Long.class)).containsOnly(OTHER, THIRD);
		assertThat(jdbc.queryForList("SELECT id FROM posts", Long.class)).containsExactly(otherPostId);
		assertThat(jdbc.queryForList("SELECT id FROM comments", Long.class)).containsExactly(keptComment);
		assertThat(jdbc.queryForList("SELECT user_id FROM post_likes", Long.class)).containsExactly(THIRD);
		assertThat(jdbc.queryForList("SELECT following_id FROM follows", Long.class)).containsExactly(THIRD);
		assertThat(jdbc.queryForList("SELECT blocked_id FROM user_blocks", Long.class)).containsExactly(THIRD);
		assertThat(jdbc.queryForList("SELECT actor_id FROM notifications", Long.class)).containsExactly(THIRD);
		assertThat(jdbc.queryForList("SELECT reporter_id || target_type || target_id FROM reports", String.class))
			.containsExactlyInAnyOrder(THIRD + "COMMENT" + keptComment, THIRD + "POST" + otherPostId);
	}

	@Test
	void refreshesCountsOfOtherPosts() throws Exception {
		insertLike(otherPostId, ERASED);
		insertLike(otherPostId, THIRD);
		insertComment(otherPostId, ERASED, false);
		insertComment(otherPostId, THIRD, false);
		insertComment(otherPostId, THIRD, true);
		long onlyLikedPostId = insertPost(THIRD);
		insertLike(onlyLikedPostId, ERASED);
		jdbc.update("UPDATE posts SET like_count = 2, comment_count = 2 WHERE id = ?", otherPostId);
		jdbc.update("UPDATE posts SET like_count = 1 WHERE id = ?", onlyLikedPostId);

		send(erasure(ERASED)).andExpect(status().isOk());

		assertThat(findCounts(otherPostId)).isEqualTo("1 1");
		assertThat(findCounts(onlyLikedPostId)).isEqualTo("0 0");
	}

	@Test
	void succeedsForRepeatedOrUnknownUser() throws Exception {
		for (long userId : List.of(ERASED, ERASED, 5_000_000_009L)) {
			send(erasure(userId)).andExpect(status().isOk());
		}
		assertThat(count("users")).isEqualTo(2);
	}

	@Test
	void ignoresOtherEventsAndRejectsMissingUserId() throws Exception {
		send(erasure(ERASED).replace("RightToErasureRequest", "SampleNotification")).andExpect(status().isOk())
			.andExpect(content().json("{}", JsonCompareMode.STRICT));

		for (String body : List.of(erasure(ERASED).replace("UserId", "Other"),
				erasure(ERASED).replace("" + ERASED, "\"" + ERASED + "\""),
				erasure(ERASED).replace("" + ERASED, "1.5"), "{\"EventType\": ")) {
			send(body).andExpect(status().isBadRequest())
				.andExpect(content().json("{\"code\": \"INVALID_REQUEST\"}", JsonCompareMode.STRICT));
		}
		assertThat(count("users")).isEqualTo(3);
	}

	private String erasure(long userId) {
		return """
				{"NotificationId": "n1", "EventType": "RightToErasureRequest",
				"EventTime": "2023-12-30T16:24:24.2118874Z", "EventPayload": {"UserId": %d, "GameIds": [1234]}}"""
			.formatted(userId);
	}

	private String sign(long time, String body) throws Exception {
		Mac mac = Mac.getInstance("HmacSHA256");
		mac.init(new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
		byte[] hash = mac.doFinal((time + "." + body).getBytes(StandardCharsets.UTF_8));
		return "t=" + time + ",v1=" + Base64.getEncoder().encodeToString(hash);
	}

	private ResultActions send(String body) throws Exception {
		return send(Instant.now().getEpochSecond(), body);
	}

	private ResultActions send(long time, String body) throws Exception {
		return mvc.perform(request(body).header("roblox-signature", sign(time, body)));
	}

	private MockHttpServletRequestBuilder request(String body) {
		return post("/webhooks/roblox/erasure").contentType(MediaType.APPLICATION_JSON).content(body);
	}

	private void expectUnauthorized(MockHttpServletRequestBuilder request) throws Exception {
		mvc.perform(request)
			.andExpect(status().isUnauthorized())
			.andExpect(content().json("{\"code\": \"UNAUTHORIZED\"}", JsonCompareMode.STRICT));
	}

	private long insertPost(long authorId) {
		return jdbc.queryForObject(
				"INSERT INTO posts (author_id, post_type, outfit_data) VALUES (?, 'OUTFIT', '{}') RETURNING id",
				Long.class, authorId);
	}

	private long insertComment(long postId, long authorId, boolean hidden) {
		return jdbc.queryForObject(
				"INSERT INTO comments (post_id, author_id, content, is_hidden) VALUES (?, ?, '댓글', ?) RETURNING id",
				Long.class, postId, authorId, hidden);
	}

	private void insertLike(long postId, long userId) {
		jdbc.update("INSERT INTO post_likes (post_id, user_id) VALUES (?, ?)", postId, userId);
	}

	private void insertNotification(long recipientId, long actorId, long postId) {
		jdbc.update("INSERT INTO notifications (recipient_id, actor_id, type, post_id) VALUES (?, ?, 'LIKE', ?)",
				recipientId, actorId, postId);
	}

	private void insertReport(long reporterId, String targetType, long targetId) {
		jdbc.update("INSERT INTO reports (reporter_id, target_type, target_id, reason) VALUES (?, ?, ?, 'SPAM')",
				reporterId, targetType, targetId);
	}

	private String findCounts(long postId) {
		return jdbc.queryForObject("SELECT like_count || ' ' || comment_count FROM posts WHERE id = ?", String.class,
				postId);
	}

	private long count(String table) {
		return jdbc.queryForObject("SELECT count(*) FROM " + table, Long.class);
	}

}
