package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;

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
class ReportApiTests {

	private static final long AUTHOR = 5_000_000_000L;

	private static final long FIRST_REPORTER = AUTHOR + 1;

	private static final long UNREGISTERED = AUTHOR + 8;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private long postId;

	private long commentId;

	@BeforeEach
	void resetUsersAndTargets() {
		deleteUsers();
		for (long id = AUTHOR; id < UNREGISTERED; id++) {
			jdbc.update("INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, 'user')", id);
		}
		postId = jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption, comment_count)
				VALUES (?, 'TEXT_CARD', 'MINT', '글', 2) RETURNING id
				""", Long.class, AUTHOR);
		insertComment();
		commentId = insertComment();
	}

	@AfterEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void savesReportOncePerUserEvenAfterItIsResolved() throws Exception {
		expectSaved(report(FIRST_REPORTER, "POST", postId));
		assertThat(jdbc.queryForMap("""
				SELECT reporter_id, target_type, target_id, reason, status, resolved_by, resolved_at FROM reports
				""")).containsEntry("reporter_id", FIRST_REPORTER)
			.containsEntry("target_type", "POST")
			.containsEntry("target_id", postId)
			.containsEntry("reason", "SPAM")
			.containsEntry("status", "OPEN")
			.containsEntry("resolved_by", null)
			.containsEntry("resolved_at", null);

		for (String status : List.of("OPEN", "ACCEPTED", "DISMISSED")) {
			resolve(FIRST_REPORTER, status);
			expectError(report(FIRST_REPORTER, "POST", postId), 409, "ALREADY_REPORTED");
		}
		assertThat(countReports()).isEqualTo(1);
		expectSaved(report(FIRST_REPORTER, "COMMENT", commentId));
	}

	@Test
	void keepsUserActiveAfterFiveReports() throws Exception {
		reportBy(5, "USER", AUTHOR);

		assertThat(countReports()).isEqualTo(5);
		assertThat(jdbc.queryForObject("SELECT status FROM users WHERE roblox_user_id = ?", String.class, AUTHOR))
			.isEqualTo("ACTIVE");
	}

	@Test
	void rejectsInvalidRequest() throws Exception {
		for (String invalid : List.of("{\"targetType\": \"TOPIC\", \"targetId\": 1, \"reason\": \"SPAM\"}",
				"{\"targetType\": \"POST\", \"targetId\": 1, \"reason\": \"BORING\"}",
				"{\"targetId\": 1, \"reason\": \"SPAM\"}", "{\"targetType\": \"POST\", \"reason\": \"SPAM\"}",
				"{\"targetType\": \"POST\", \"targetId\": 1}")) {
			expectError(send(UNREGISTERED, invalid), 400, "INVALID_REQUEST");
		}
		expectError(report(UNREGISTERED, "USER", UNREGISTERED), 400, "INVALID_REQUEST");
		expectError(report(AUTHOR, "USER", AUTHOR), 400, "INVALID_REQUEST");
		expectError(report(AUTHOR, "POST", postId), 400, "INVALID_REQUEST");
		expectError(report(AUTHOR, "COMMENT", commentId), 400, "INVALID_REQUEST");
		assertThat(countReports()).isZero();
	}

	@Test
	void rejectsUnregisteredReporterAndMissingTarget() throws Exception {
		expectError(report(UNREGISTERED, "POST", postId + 1), 404, "USER_NOT_FOUND");
		expectError(report(FIRST_REPORTER, "POST", postId + 1), 404, "NOT_FOUND");
		expectError(report(FIRST_REPORTER, "COMMENT", commentId + 1), 404, "NOT_FOUND");
		expectError(report(FIRST_REPORTER, "USER", UNREGISTERED), 404, "NOT_FOUND");
		assertThat(countReports()).isZero();
	}

	@Test
	void rejectsHiddenTargetEvenWhenAlreadyReported() throws Exception {
		expectSaved(report(FIRST_REPORTER, "POST", postId));
		expectSaved(report(FIRST_REPORTER, "COMMENT", commentId));
		jdbc.update("UPDATE comments SET is_hidden = true");
		expectError(report(FIRST_REPORTER, "COMMENT", commentId), 404, "NOT_FOUND");
		jdbc.update("UPDATE posts SET is_hidden = true");
		expectError(report(FIRST_REPORTER, "POST", postId), 404, "NOT_FOUND");
	}

	@Test
	void rejectsOwnHiddenPostAndCommentAsInvalidRequest() throws Exception {
		jdbc.update("UPDATE comments SET is_hidden = true");
		expectError(report(AUTHOR, "COMMENT", commentId), 400, "INVALID_REQUEST");
		jdbc.update("UPDATE posts SET is_hidden = true");
		expectError(report(AUTHOR, "POST", postId), 400, "INVALID_REQUEST");
	}

	@Test
	void allowsSuspendedReporter() throws Exception {
		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id = ?", FIRST_REPORTER);

		expectSaved(report(FIRST_REPORTER, "POST", postId));
	}

	@Test
	void hidesPostWhenFifthUserReports() throws Exception {
		reportBy(4, "POST", postId);
		expectError(report(FIRST_REPORTER, "POST", postId), 409, "ALREADY_REPORTED");
		assertThat(isHidden("posts", postId)).isFalse();

		expectSaved(report(FIRST_REPORTER + 4, "POST", postId));

		assertThat(isHidden("posts", postId)).isTrue();
	}

	@Test
	void hidesCommentWhenFifthUserReportsAndLowersCommentCount() throws Exception {
		reportBy(4, "COMMENT", commentId);
		assertThat(isHidden("comments", commentId)).isFalse();
		assertThat(findCommentCount()).isEqualTo(2);

		expectSaved(report(FIRST_REPORTER + 4, "COMMENT", commentId));

		assertThat(isHidden("comments", commentId)).isTrue();
		assertThat(findCommentCount()).isEqualTo(1);
		assertThat(isHidden("posts", postId)).isFalse();
	}

	@Test
	void excludesResolvedReportsFromThreshold() throws Exception {
		reportBy(4, "POST", postId);
		resolve(FIRST_REPORTER, "ACCEPTED");
		resolve(FIRST_REPORTER + 1, "DISMISSED");

		expectSaved(report(FIRST_REPORTER + 4, "POST", postId));
		expectSaved(report(FIRST_REPORTER + 5, "POST", postId));
		assertThat(isHidden("posts", postId)).isFalse();

		expectSaved(report(FIRST_REPORTER + 6, "POST", postId));
		assertThat(isHidden("posts", postId)).isTrue();
	}

	private void reportBy(int reporterCount, String targetType, long targetId) throws Exception {
		for (int i = 0; i < reporterCount; i++) {
			expectSaved(report(FIRST_REPORTER + i, targetType, targetId));
		}
	}

	private ResultActions report(long userId, String targetType, long targetId) throws Exception {
		return send(userId, "{\"targetType\": \"%s\", \"targetId\": %d, \"reason\": \"SPAM\"}".formatted(targetType,
				targetId));
	}

	private ResultActions send(long userId, String json) throws Exception {
		return mvc.perform(post("/api/reports").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", userId)
			.contentType(MediaType.APPLICATION_JSON)
			.content(json));
	}

	private void expectSaved(ResultActions result) throws Exception {
		result.andExpect(status().isOk()).andExpect(content().json("{}", JsonCompareMode.STRICT));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private void resolve(long reporterId, String status) {
		jdbc.update("UPDATE reports SET status = ? WHERE reporter_id = ?", status, reporterId);
	}

	private long insertComment() {
		return jdbc.queryForObject(
				"INSERT INTO comments (post_id, author_id, content) VALUES (?, ?, '댓글') RETURNING id", Long.class,
				postId, AUTHOR);
	}

	private boolean isHidden(String table, long id) {
		return jdbc.queryForObject("SELECT is_hidden FROM " + table + " WHERE id = ?", Boolean.class, id);
	}

	private int findCommentCount() {
		return jdbc.queryForObject("SELECT comment_count FROM posts WHERE id = ?", Integer.class, postId);
	}

	private int countReports() {
		return jdbc.queryForObject("SELECT count(*) FROM reports", Integer.class);
	}

}
