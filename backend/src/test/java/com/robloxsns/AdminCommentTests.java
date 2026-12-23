package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class AdminCommentTests {

	private static final long USER_ID = 5_000_000_000L;

	private static final String UNHIDE = "{\"hidden\": false}";

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private long postId;

	private long visibleId;

	private long hiddenId;

	private long otherHiddenId;

	@BeforeEach
	void createPostWithOneVisibleAndTwoHiddenComments() {
		deleteUsers();
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, 'user', 'minsu_01')",
				USER_ID);
		postId = jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption, comment_count)
				VALUES (?, 'TEXT_CARD', 'MINT', '글', 1) RETURNING id
				""", Long.class, USER_ID);
		visibleId = insertComment(false);
		hiddenId = insertComment(true);
		otherHiddenId = insertComment(true);
	}

	@AfterEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void unhidesOnlyTheTargetCommentAndCountsIt() throws Exception {
		expectListed(visibleId);
		for (int i = 0; i < 2; i++) {
			expect(asAdmin(unhide(hiddenId)), 200, "{}");
			expectListed(hiddenId, visibleId);
			assertThat(commentCount()).isEqualTo(2);
		}
	}

	@Test
	void deletesHiddenAndVisibleCommentsAndKeepsCountCorrect() throws Exception {
		expect(asAdmin(remove(hiddenId)), 200, "{}");
		assertThat(comments()).containsExactly(Map.entry(visibleId, false), Map.entry(otherHiddenId, true));
		expectListed(visibleId);
		assertThat(commentCount()).isEqualTo(1);

		expect(asAdmin(remove(visibleId)), 200, "{}");
		assertThat(comments()).containsExactly(Map.entry(otherHiddenId, true));
		expectListed();
		assertThat(commentCount()).isZero();
	}

	@Test
	void rejectsMissingComment() throws Exception {
		expect(asAdmin(unhide(0)), 404, "{\"code\": \"NOT_FOUND\"}");
		expect(asAdmin(remove(0)), 404, "{\"code\": \"NOT_FOUND\"}");
	}

	@Test
	void requiresAdminSession() throws Exception {
		String unauthorized = "{\"code\": \"UNAUTHORIZED\"}";
		expect(unhide(hiddenId), 401, unauthorized);
		expect(remove(hiddenId), 401, unauthorized);
		expect(unhide(hiddenId).header("X-Server-Secret", serverSecret), 401, unauthorized);
		expect(remove(hiddenId).header("X-Server-Secret", serverSecret), 401, unauthorized);
		expectUnchanged();

		expect(asAdmin(unhide(hiddenId)), 200, "{}");
		expect(asAdmin(remove(hiddenId)), 200, "{}");
	}

	@Test
	void rejectsHiddenValueOtherThanFalse() throws Exception {
		for (String body : List.of("{\"hidden\": true}", "{\"hidden\": null}", "{}")) {
			expect(asAdmin(patch("/admin/comments/" + hiddenId).content(body)), 400, "{\"code\": \"INVALID_REQUEST\"}");
		}
		expectUnchanged();
	}

	private MockHttpServletRequestBuilder unhide(long commentId) {
		return patch("/admin/comments/" + commentId).content(UNHIDE);
	}

	private MockHttpServletRequestBuilder remove(long commentId) {
		return delete("/admin/comments/" + commentId);
	}

	private MockHttpServletRequestBuilder asAdmin(MockHttpServletRequestBuilder request) {
		return request.sessionAttr(AdminSessionFilter.LOGIN_ID, "admin");
	}

	private void expect(MockHttpServletRequestBuilder request, int status, String json) throws Exception {
		mvc.perform(request.contentType(MediaType.APPLICATION_JSON))
			.andExpect(status().is(status))
			.andExpect(content().json(json, JsonCompareMode.STRICT));
	}

	private void expectListed(long... commentIds) throws Exception {
		ResultActions result = mvc
			.perform(get("/api/posts/" + postId + "/comments").header("X-Server-Secret", serverSecret)
				.header("X-Roblox-User-Id", USER_ID))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.comments.length()").value(commentIds.length));
		for (int i = 0; i < commentIds.length; i++) {
			result.andExpect(jsonPath("$.comments[" + i + "].id").value(commentIds[i]));
		}
	}

	private void expectUnchanged() {
		assertThat(comments()).containsExactly(Map.entry(visibleId, false), Map.entry(hiddenId, true),
				Map.entry(otherHiddenId, true));
		assertThat(commentCount()).isEqualTo(1);
	}

	private long insertComment(boolean hidden) {
		return jdbc.queryForObject(
				"INSERT INTO comments (post_id, author_id, content, is_hidden) VALUES (?, ?, '댓글', ?) RETURNING id",
				Long.class, postId, USER_ID, hidden);
	}

	private int commentCount() {
		return jdbc.queryForObject("SELECT comment_count FROM posts WHERE id = ?", Integer.class, postId);
	}

	private List<Map.Entry<Long, Boolean>> comments() {
		return jdbc.query("SELECT id, is_hidden FROM comments ORDER BY id",
				(rs, row) -> Map.entry(rs.getLong("id"), rs.getBoolean("is_hidden")));
	}

}
