package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;
import java.util.Map;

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
class CommentApiTests {

	private static final long COMMENTER = 5_000_000_000L;

	private static final long POST_AUTHOR = 5_000_000_001L;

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
		insertUser(COMMENTER, "minsu_01");
		insertUser(POST_AUTHOR, "author");
		postId = insertPost();
	}

	@AfterEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void returnsSavedCommentAndSharesCooldownWithPosts() throws Exception {
		send("/api/posts", "{\"type\": \"TEXT_CARD\", \"bgPreset\": \"MINT\", \"caption\": \"글\"}")
			.andExpect(status().isOk());
		expectError(create(postId, "\"예뻐요\""), 429, "TEXT_COOLDOWN");
		assertThat(findCommentCount()).isZero();
		jdbc.update("UPDATE users SET last_text_submitted_at = now() - interval '61 seconds'");

		ResultActions result = create(postId, "\"예뻐요\"");

		Map<String, Object> saved = jdbc.queryForMap("""
				SELECT id, floor(extract(epoch FROM created_at))::bigint AS created FROM comments
				WHERE post_id = ? AND author_id = ? AND content = '예뻐요'
				""", postId, COMMENTER);
		result.andExpect(status().isOk()).andExpect(content().json("""
				{"id": %s, "authorId": %d, "authorHandle": "minsu_01", "content": "예뻐요", "createdAt": %s}
				""".formatted(saved.get("id"), COMMENTER, saved.get("created")), JsonCompareMode.STRICT));
		assertThat(findCommentCount()).isEqualTo(1);
		expectError(create(postId, "\"또\""), 429, "TEXT_COOLDOWN");
		assertThat(findCommentCount()).isEqualTo(1);
	}

	@Test
	void rejectsDisallowedAuthorAndPostWithoutStartingCooldown() throws Exception {
		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id = ?", COMMENTER);
		expectError(create(postId, "\"a\""), 403, "ACCOUNT_SUSPENDED");
		jdbc.update("UPDATE users SET status = 'ACTIVE'");

		for (List<Long> block : List.of(List.of(COMMENTER, POST_AUTHOR), List.of(POST_AUTHOR, COMMENTER))) {
			jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", block.get(0), block.get(1));
			expectError(create(postId, "\"a\""), 404, "NOT_FOUND");
			jdbc.update("DELETE FROM user_blocks");
		}
		expectError(create(postId + 1, "\"a\""), 404, "NOT_FOUND");
		jdbc.update("UPDATE posts SET is_hidden = true");
		expectError(create(postId, "\"a\""), 404, "NOT_FOUND");
		jdbc.update("UPDATE posts SET is_hidden = false");

		assertThat(findCommentCount()).isZero();
		assertThat(jdbc.queryForMap("SELECT last_text_submitted_at FROM users WHERE roblox_user_id = ?", COMMENTER))
			.containsEntry("last_text_submitted_at", null);
		create(postId, "\"a\"").andExpect(status().isOk());
	}

	@Test
	void rejectsInvalidContentAndSavesLongestContent() throws Exception {
		for (String invalid : List.of("null", "\"\"", "\" \\n \"", "\"a\\u0000b\"", "\"" + "😀".repeat(101) + "\"")) {
			expectError(create(postId, invalid), 400, "INVALID_TEXT");
		}
		assertThat(findCommentCount()).isZero();

		create(postId, "\"" + "😀".repeat(100) + "\"").andExpect(status().isOk());
		assertThat(jdbc.queryForObject("SELECT content FROM comments", String.class)).isEqualTo("😀".repeat(100));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private ResultActions create(long postId, String content) throws Exception {
		return send("/api/posts/" + postId + "/comments", "{\"content\": " + content + "}");
	}

	private ResultActions send(String path, String json) throws Exception {
		return mvc.perform(post(path).header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", COMMENTER)
			.contentType(MediaType.APPLICATION_JSON)
			.content(json));
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, 'user', ?)", id, handle);
	}

	private long insertPost() {
		return jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption) VALUES (?, 'TEXT_CARD', 'MINT', '글')
				RETURNING id
				""", Long.class, POST_AUTHOR);
	}

	private int findCommentCount() {
		return jdbc.queryForObject("SELECT comment_count FROM posts WHERE id = ?", Integer.class, postId);
	}

}
