package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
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
		insertUser(COMMENTER, "minsu_01");
		insertUser(POST_AUTHOR, "author");
		insertUser(OTHER, "other");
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

	@Test
	void deletesCommentOnlyByCommentAuthorOrPostAuthor() throws Exception {
		long first = insertComment(false);
		long second = insertComment(false);
		insertComment(false);
		jdbc.update("UPDATE posts SET comment_count = 3");

		expectError(remove(OTHER, first), 404, "NOT_FOUND");
		expectError(remove(OTHER + 1, first), 404, "USER_NOT_FOUND");
		assertThat(findCommentCount()).isEqualTo(3);

		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id = ?", COMMENTER);
		remove(COMMENTER, first).andExpect(status().isOk())
			.andExpect(content().json("{}", JsonCompareMode.STRICT));
		assertThat(findCommentCount()).isEqualTo(2);
		remove(POST_AUTHOR, second).andExpect(status().isOk());
		assertThat(findCommentCount()).isEqualTo(1);
		expectError(remove(COMMENTER, first), 404, "NOT_FOUND");
	}

	@Test
	void readsVisibleCommentsOnceAcrossPages() throws Exception {
		long first = insertComment(false);
		long second = insertComment(false);
		insertComment(true);
		long third = insertComment(false);
		create(postId, "\"a\"").andExpect(status().isOk());
		assertThat(findCommentCount()).isEqualTo(4);
		long fourth = jdbc.queryForObject("SELECT max(id) FROM comments", Long.class);

		expectPage(list(postId, "limit=2"), List.of(fourth, third), third);
		expectPage(list(postId, "limit=2&cursor=" + third), List.of(second, first), null);
		list(postId, "cursor=" + second).andExpect(content().json("""
				{"comments": [{"id": %d, "authorId": %d, "authorHandle": "minsu_01", "content": "댓글",
				"createdAt": 1766448000}], "nextCursor": null}
				""".formatted(first, COMMENTER), JsonCompareMode.STRICT));
	}

	@Test
	void appliesListLimitsAndRejectsMissingOrHiddenPost() throws Exception {
		for (int i = 0; i < 21; i++) {
			insertComment(false);
		}
		list(postId, "").andExpect(jsonPath("$.comments.length()").value(20));
		list(postId, "limit=50").andExpect(jsonPath("$.comments.length()").value(21));
		for (String invalid : List.of("limit=0", "limit=51", "cursor=0", "cursor=-1")) {
			expectError(list(postId, invalid), 400, "INVALID_REQUEST");
		}
		expectError(list(postId + 1, ""), 404, "NOT_FOUND");
		jdbc.update("UPDATE posts SET is_hidden = true");
		expectError(list(postId, ""), 404, "NOT_FOUND");
	}

	private void expectPage(ResultActions result, List<Long> commentIds, Long nextCursor) throws Exception {
		result.andExpect(status().isOk()).andExpect(jsonPath("$.comments.length()").value(commentIds.size()));
		for (int i = 0; i < commentIds.size(); i++) {
			result.andExpect(jsonPath("$.comments[" + i + "].id").value(commentIds.get(i)));
		}
		assertThat(result.andReturn().getResponse().getContentAsString()).contains("\"nextCursor\":" + nextCursor);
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

	private ResultActions list(long postId, String query) throws Exception {
		return mvc.perform(get("/api/posts/" + postId + "/comments?" + query).header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", OTHER));
	}

	private ResultActions remove(long userId, long commentId) throws Exception {
		return mvc.perform(delete("/api/comments/{id}", commentId).header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", userId));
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

	private long insertComment(boolean hidden) {
		return jdbc.queryForObject("""
				INSERT INTO comments (post_id, author_id, content, is_hidden, created_at)
				VALUES (?, ?, '댓글', ?, to_timestamp(1766448000)) RETURNING id
				""", Long.class, postId, COMMENTER, hidden);
	}

	private int findCommentCount() {
		return jdbc.queryForObject("SELECT comment_count FROM posts WHERE id = ?", Integer.class, postId);
	}

}
