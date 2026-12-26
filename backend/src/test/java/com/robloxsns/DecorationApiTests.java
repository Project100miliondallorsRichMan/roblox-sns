package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class DecorationApiTests {

	private static final long ME = 5_000_000_000L;

	private static final String DAY_START = "2026-01-01T00:00:00Z";

	private static final String DAY_END = "2026-01-01T23:59:59Z";

	private static final String NEXT_DAY_START = "2026-01-02T00:00:00Z";

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@BeforeEach
	void resetUsers() {
		deleteUsersAndTopics();
		for (long id = ME; id <= ME + 6; id++) {
			jdbc.update("INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, 'user')", id);
		}
	}

	@AfterEach
	void deleteUsersAndTopics() {
		jdbc.update("DELETE FROM users");
		jdbc.update("DELETE FROM daily_topics");
	}

	@Test
	void returnsAllDecorationsInOrderWithoutActivity() throws Exception {
		find(ME).andExpect(status().isOk()).andExpect(content().json("""
				{"points": 0, "decorations": [
				{"type": "BACKGROUND", "name": "SUNSET", "requiredPoints": 50},
				{"type": "BORDER", "name": "SILVER", "requiredPoints": 100},
				{"type": "BACKGROUND", "name": "NIGHT", "requiredPoints": 200},
				{"type": "BORDER", "name": "GOLD", "requiredPoints": 300}]}
				""", JsonCompareMode.STRICT));
	}

	@Test
	void countsPostsOncePerUtcDayAndAddsTopicOfSameDay() throws Exception {
		long topic = insertTopic("2026-01-01");
		insertPost(ME, null, DAY_START);
		insertPost(ME, null, "2026-01-01T12:00:00Z");
		insertPost(ME, null, DAY_END);
		expectPoints(5);

		insertPost(ME, topic, NEXT_DAY_START);
		expectPoints(10);

		insertPost(ME, topic, DAY_END);
		insertPost(ME, topic, DAY_START);
		expectPoints(20);
	}

	@Test
	void countsUpToFiveCommentedAuthorsPerDay() throws Exception {
		insertComment(insertPost(ME, null, NEXT_DAY_START), DAY_START);
		expectPoints(5);
		jdbc.update("DELETE FROM posts");

		insertComment(insertPost(ME + 1, null, DAY_START), DAY_START);
		insertComment(insertPost(ME + 1, null, DAY_START), DAY_END);
		expectPoints(1);

		for (long author = ME + 2; author <= ME + 6; author++) {
			insertComment(insertPost(author, null, DAY_START), DAY_START);
		}
		expectPoints(5);

		insertPost(ME, insertTopic("2026-01-01"), DAY_START);
		insertPost(ME, null, DAY_END);
		expectPoints(20);

		insertComment(insertPost(ME + 1, null, DAY_START), NEXT_DAY_START);
		expectPoints(21);
	}

	@Test
	void excludesHiddenAndDeletedActivityButKeepsCommentOnHiddenPost() throws Exception {
		long mine = insertPost(ME, null, DAY_START);
		long others = insertPost(ME + 1, null, DAY_START);
		long comment = insertComment(others, DAY_START);
		expectPoints(6);

		jdbc.update("UPDATE posts SET is_hidden = true WHERE id = ?", others);
		expectPoints(6);
		jdbc.update("UPDATE comments SET is_hidden = true WHERE id = ?", comment);
		expectPoints(5);
		jdbc.update("UPDATE posts SET is_hidden = true WHERE id = ?", mine);
		expectPoints(0);

		jdbc.update("UPDATE posts SET is_hidden = false");
		jdbc.update("UPDATE comments SET is_hidden = false");
		expectPoints(6);
		jdbc.update("DELETE FROM posts WHERE id = ?", mine);
		expectPoints(1);
		jdbc.update("DELETE FROM posts WHERE id = ?", others);
		expectPoints(0);
	}

	@Test
	void rejectsUnknownUserAndAllowsSuspendedUser() throws Exception {
		find(ME + 7).andExpect(status().isNotFound())
			.andExpect(content().json("{\"code\": \"USER_NOT_FOUND\"}", JsonCompareMode.STRICT));

		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id = ?", ME);
		expectPoints(0);
	}

	@Test
	void savesNewBackgroundAndOnlyKnownBorders() {
		jdbc.update("INSERT INTO posts (author_id, post_type, bg_preset, caption) VALUES (?, 'TEXT_CARD', 'SUNSET', '글')",
				ME);
		assertThat(jdbc.queryForObject("SELECT bg_preset FROM posts", String.class)).isEqualTo("SUNSET");

		jdbc.update("UPDATE users SET border = 'SILVER' WHERE roblox_user_id = ?", ME);
		assertThatThrownBy(() -> jdbc.update("UPDATE users SET border = 'BRONZE' WHERE roblox_user_id = ?", ME))
			.isInstanceOf(DataIntegrityViolationException.class)
			.hasMessageContaining("users_border_check");
	}

	private void expectPoints(int points) throws Exception {
		find(ME).andExpect(status().isOk()).andExpect(jsonPath("$.points").value(points));
	}

	private ResultActions find(long userId) throws Exception {
		return mvc.perform(get("/api/users/me/decorations").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", userId));
	}

	private long insertTopic(String date) {
		return jdbc.queryForObject(
				"INSERT INTO daily_topics (topic_date, title) VALUES (?::date, '주제') RETURNING id", Long.class, date);
	}

	private long insertPost(long authorId, Long topicId, String createdAt) {
		return jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption, topic_id, created_at)
				VALUES (?, 'TEXT_CARD', 'MINT', '글', ?, ?::timestamptz) RETURNING id
				""", Long.class, authorId, topicId, createdAt);
	}

	private long insertComment(long postId, String createdAt) {
		return jdbc.queryForObject("""
				INSERT INTO comments (post_id, author_id, content, created_at)
				VALUES (?, ?, '댓글', ?::timestamptz) RETURNING id
				""", Long.class, postId, ME, createdAt);
	}

}
