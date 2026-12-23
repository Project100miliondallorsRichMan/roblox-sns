package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.awaitility.Awaitility.await;
import static org.hamcrest.Matchers.equalTo;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.stream.LongStream;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.util.function.ThrowingConsumer;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class AdminReportTests {

	private static final long AUTHOR = 5_000_000_000L;

	private static final long REPORTER = AUTHOR + 1;

	private static final long DELETED_ID = 9_000_000_000L;

	private static final String LOGIN_ID = "report-admin";

	private static final String OTHER_LOGIN_ID = "report-other-admin";

	private static final String ACCEPT = "{\"status\": \"ACCEPTED\"}";

	private static final String DISMISS = "{\"status\": \"DISMISSED\"}";

	private static final String INVALID = "{\"code\": \"INVALID_REQUEST\"}";

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Autowired
	private TransactionTemplate transaction;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private long postId;

	private long adminId;

	private long otherAdminId;

	@BeforeEach
	void createUsersPostAndAdmins() {
		deleteUsersAndAdmins();
		for (long id = AUTHOR; id <= AUTHOR + 6; id++) {
			jdbc.update("INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, 'user')", id);
		}
		jdbc.update("UPDATE users SET handle = 'minsu_01' WHERE roblox_user_id = ?", AUTHOR);
		postId = insertTextCard("오늘은 초록", false);
		otherAdminId = insertAdmin(OTHER_LOGIN_ID);
		adminId = insertAdmin(LOGIN_ID);
	}

	@AfterEach
	void deleteUsersAndAdmins() {
		jdbc.update("DELETE FROM users");
		jdbc.update("DELETE FROM admin_accounts WHERE login_id IN (?, ?)", LOGIN_ID, OTHER_LOGIN_ID);
	}

	@Test
	void rejectsRequestsWithoutAdminSession() throws Exception {
		long id = insertReport(REPORTER, "POST", postId);
		String unauthorized = "{\"code\": \"UNAUTHORIZED\"}";

		expect(get("/admin/reports"), 401, unauthorized);
		expect(patch("/admin/reports/" + id).content(ACCEPT), 401, unauthorized);
		expect(get("/admin/reports").header("X-Server-Secret", serverSecret), 401, unauthorized);
		expect(patch("/admin/reports/" + id).header("X-Server-Secret", serverSecret).content(ACCEPT), 401,
				unauthorized);

		assertThat(statusOf(id)).isEqualTo("OPEN");
	}

	@Test
	void describesEveryKindOfTarget() throws Exception {
		long hiddenPostId = insertTextCard("숨긴 글", true);
		long outfitId = jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, outfit_data) VALUES (?, 'OUTFIT', '{}') RETURNING id
				""", Long.class, AUTHOR);
		long commentId = insertComment("댓글", false);
		long hiddenCommentId = insertComment("숨긴 댓글", true);

		String expected = String.join(",",
				report(insertReport(REPORTER, "POST", postId), "POST", postId, "\"오늘은 초록\"", false, false),
				report(insertReport(REPORTER, "POST", hiddenPostId), "POST", hiddenPostId, "\"숨긴 글\"", true, false),
				report(insertReport(REPORTER, "POST", outfitId), "POST", outfitId, "null", false, false),
				report(insertReport(REPORTER, "COMMENT", commentId), "COMMENT", commentId, "\"댓글\"", false, false),
				report(insertReport(REPORTER, "COMMENT", hiddenCommentId), "COMMENT", hiddenCommentId, "\"숨긴 댓글\"",
						true, false),
				report(insertReport(REPORTER, "USER", AUTHOR), "USER", AUTHOR, "\"minsu_01\"", false, false),
				report(insertReport(REPORTER, "USER", AUTHOR + 2), "USER", AUTHOR + 2, "null", false, false),
				report(insertReport(REPORTER, "POST", DELETED_ID), "POST", DELETED_ID, "null", false, true),
				report(insertReport(REPORTER, "COMMENT", DELETED_ID), "COMMENT", DELETED_ID, "null", false, true),
				report(insertReport(REPORTER, "USER", DELETED_ID), "USER", DELETED_ID, "null", false, true));

		mvc.perform(asAdmin(get("/admin/reports")))
			.andExpect(status().isOk())
			.andExpect(content().json("{\"reports\": [" + expected + "], \"nextCursor\": null}",
					JsonCompareMode.LENIENT));
	}

	@Test
	void returnsExactlyTheDocumentedFields() throws Exception {
		long id = insertReport(REPORTER, "POST", postId);

		expect(asAdmin(get("/admin/reports")), 200, "{\"reports\": ["
				+ report(id, "POST", postId, "\"오늘은 초록\"", false, false) + "], \"nextCursor\": null}");
	}

	@Test
	void readsTargetOnlyFromTheReportedType() throws Exception {
		jdbc.update("""
				INSERT INTO comments (id, post_id, author_id, content) OVERRIDING SYSTEM VALUE VALUES (?, ?, ?, '댓글')
				""", DELETED_ID, postId, AUTHOR);
		jdbc.update("""
				INSERT INTO posts (id, author_id, post_type, bg_preset, caption)
				OVERRIDING SYSTEM VALUE VALUES (?, ?, 'TEXT_CARD', 'MINT', '글')
				""", DELETED_ID + 1, AUTHOR);
		long postReport = insertReport(REPORTER, "POST", DELETED_ID);
		long commentReport = insertReport(REPORTER, "COMMENT", DELETED_ID + 1);
		long userIdReport = insertReport(REPORTER, "POST", AUTHOR);

		expect(asAdmin(get("/admin/reports")), 200, "{\"reports\": [" + String.join(",",
				report(userIdReport, "POST", AUTHOR, "null", false, true),
				report(commentReport, "COMMENT", DELETED_ID + 1, "null", false, true),
				report(postReport, "POST", DELETED_ID, "null", false, true)) + "], \"nextCursor\": null}");
	}

	@Test
	void pagesFromNewestToOldest() throws Exception {
		List<Long> ids = LongStream.rangeClosed(1, 21).mapToObj(i -> insertReport(REPORTER, "POST", DELETED_ID + i))
			.toList();

		expectPage("", ids.subList(1, 21).reversed(), ids.get(1));
		expectPage("?cursor=" + ids.get(1), ids.subList(0, 1), null);
		expectPage("?limit=1", ids.subList(20, 21), ids.get(20));
		expectPage("?limit=2&cursor=" + ids.get(2), ids.subList(0, 2).reversed(), null);
		expectPage("?limit=50", ids.reversed(), null);
	}

	@Test
	void filtersByStatus() throws Exception {
		long open = insertReport(REPORTER, "POST", DELETED_ID);
		long accepted = insertReport(REPORTER, "POST", DELETED_ID + 1);
		long dismissed = insertReport(REPORTER, "POST", DELETED_ID + 2);
		jdbc.update("UPDATE reports SET status = 'ACCEPTED' WHERE id = ?", accepted);
		jdbc.update("UPDATE reports SET status = 'DISMISSED' WHERE id = ?", dismissed);

		expectPage("", List.of(open), null);
		expectPage("?status=OPEN", List.of(open), null);
		expectPage("?status=ACCEPTED", List.of(accepted), null);
		expectPage("?status=DISMISSED", List.of(dismissed), null);
	}

	@Test
	void rejectsInvalidQuery() throws Exception {
		for (String query : List.of("status=open", "status=CLOSED", "limit=0", "limit=51", "limit=a", "cursor=0",
				"cursor=-1", "cursor=a")) {
			expect(asAdmin(get("/admin/reports?" + query)), 400, INVALID);
		}
	}

	@Test
	void resolvesOpenReportsOfTheSameTargetOnly() throws Exception {
		long chosen = insertReport(REPORTER, "POST", postId);
		long sameTarget = insertReport(REPORTER + 1, "POST", postId);
		long otherPost = insertReport(REPORTER, "POST", postId + 1);
		long otherType = insertReport(REPORTER, "COMMENT", postId);

		expect(asAdmin(patch("/admin/reports/" + chosen).content(ACCEPT)), 200, "{}");

		for (long id : List.of(chosen, sameTarget)) {
			assertThat(jdbc.queryForMap("""
					SELECT status, resolved_by, resolved_at BETWEEN now() - interval '1 minute' AND now() AS resolved_now
					FROM reports WHERE id = ?
					""", id)).isEqualTo(Map.of("status", "ACCEPTED", "resolved_by", adminId, "resolved_now", true));
		}
		for (long id : List.of(otherPost, otherType)) {
			assertThat(jdbc.queryForMap("SELECT status, resolved_by, resolved_at FROM reports WHERE id = ?", id))
				.containsEntry("status", "OPEN")
				.containsEntry("resolved_by", null)
				.containsEntry("resolved_at", null);
		}
	}

	@Test
	void keepsRecordsWhenReportIsAlreadyResolved() throws Exception {
		long resolved = insertReport(REPORTER, "POST", postId);
		long resolvedEarlier = insertReport(REPORTER + 1, "POST", postId);
		jdbc.update("UPDATE reports SET status = 'DISMISSED', resolved_by = ?, resolved_at = '2026-01-01T00:00:00Z'",
				otherAdminId);
		long open = insertReport(REPORTER + 2, "POST", postId);
		List<Map<String, Object>> before = reports();

		expect(asAdmin(patch("/admin/reports/" + resolved).content(ACCEPT)), 200, "{}");
		assertThat(reports()).isEqualTo(before);

		expect(asAdmin(patch("/admin/reports/" + open).content(ACCEPT)), 200, "{}");
		assertThat(statusOf(open)).isEqualTo("ACCEPTED");
		assertThat(statusOf(resolvedEarlier)).isEqualTo("DISMISSED");
	}

	@Test
	void rejectsInvalidStatusAndMissingReport() throws Exception {
		long id = insertReport(REPORTER, "POST", postId);

		for (String body : List.of("{\"status\": \"OPEN\"}", "{\"status\": \"accepted\"}", "{\"status\": null}",
				"{}")) {
			expect(asAdmin(patch("/admin/reports/" + id).content(body)), 400, INVALID);
		}
		expect(asAdmin(patch("/admin/reports/0").content(ACCEPT)), 404, "{\"code\": \"NOT_FOUND\"}");
		assertThat(statusOf(id)).isEqualTo("OPEN");
	}

	@ParameterizedTest
	@ValueSource(strings = { "POST", "COMMENT" })
	void dismissUnhidesTargetAndKeepsItVisibleAfterOneMoreReport(String targetType) throws Exception {
		long targetId = createTarget(targetType);
		reportByUsers(5, targetType, targetId);
		assertThat(isHidden(targetType, targetId)).isTrue();
		assertThat(commentCount()).isEqualTo(targetType.equals("POST") ? 2 : 1);

		expect(asAdmin(patch("/admin/reports/" + latestReportId()).content(DISMISS)), 200, "{}");
		assertThat(isHidden(targetType, targetId)).isFalse();
		assertThat(commentCount()).isEqualTo(2);
		report(REPORTER + 5, targetType, targetId);

		assertThat(isHidden(targetType, targetId)).isFalse();
		assertThat(statuses()).containsExactly("DISMISSED", "DISMISSED", "DISMISSED", "DISMISSED", "DISMISSED", "OPEN");
	}

	@ParameterizedTest
	@ValueSource(strings = { "POST", "COMMENT" })
	void dismissingResolvedReportAgainKeepsTargetHidden(String targetType) throws Exception {
		long targetId = createTarget(targetType);
		reportByUsers(5, targetType, targetId);
		long id = latestReportId();
		expect(asAdmin(patch("/admin/reports/" + id).content(DISMISS)), 200, "{}");
		assertThat(isHidden(targetType, targetId)).isFalse();
		jdbc.update("UPDATE " + table(targetType) + " SET is_hidden = true WHERE id = ?", targetId);

		expect(asAdmin(patch("/admin/reports/" + id).content(DISMISS)), 200, "{}");

		assertThat(isHidden(targetType, targetId)).isTrue();
	}

	@ParameterizedTest
	@ValueSource(strings = { "POST", "COMMENT" })
	void acceptKeepsTargetHidden(String targetType) throws Exception {
		long targetId = createTarget(targetType);
		reportByUsers(5, targetType, targetId);

		expect(asAdmin(patch("/admin/reports/" + latestReportId()).content(ACCEPT)), 200, "{}");

		assertThat(isHidden(targetType, targetId)).isTrue();
		assertThat(statuses()).containsOnly("ACCEPTED");
	}

	@ParameterizedTest
	@ValueSource(strings = { "POST", "COMMENT", "USER" })
	void dismissesReportOfDeletedTarget(String targetType) throws Exception {
		long id = insertReport(REPORTER, targetType, DELETED_ID);

		expect(asAdmin(patch("/admin/reports/" + id).content(DISMISS)), 200, "{}");

		assertThat(statusOf(id)).isEqualTo("DISMISSED");
	}

	@ParameterizedTest
	@ValueSource(strings = { "POST", "COMMENT" })
	void dismissWaitsForReportInProgressAndResolvesIt(String targetType) throws Exception {
		long targetId = createTarget(targetType);
		reportByUsers(4, targetType, targetId);
		long id = latestReportId();

		runWhileFirstIsUncommitted(reportRequest(REPORTER + 4, targetType, targetId),
				asAdmin(patch("/admin/reports/" + id).content(DISMISS)));

		assertThat(isHidden(targetType, targetId)).isFalse();
		assertThat(commentCount()).isEqualTo(2);
		assertThat(statuses()).hasSize(5).containsOnly("DISMISSED");
	}

	@ParameterizedTest
	@ValueSource(strings = { "POST", "COMMENT" })
	void reportWaitsForDismissInProgressAndStaysOpen(String targetType) throws Exception {
		long targetId = createTarget(targetType);
		reportByUsers(4, targetType, targetId);
		long id = latestReportId();

		runWhileFirstIsUncommitted(asAdmin(patch("/admin/reports/" + id).content(DISMISS)),
				reportRequest(REPORTER + 4, targetType, targetId));

		assertThat(isHidden(targetType, targetId)).isFalse();
		assertThat(commentCount()).isEqualTo(2);
		assertThat(statuses()).containsExactly("DISMISSED", "DISMISSED", "DISMISSED", "DISMISSED", "OPEN");
	}

	private void runWhileFirstIsUncommitted(MockHttpServletRequestBuilder first, MockHttpServletRequestBuilder second)
			throws Exception {
		ThrowingConsumer<MockHttpServletRequestBuilder> send = request -> expect(request, 200, "{}");
		try (ExecutorService executor = Executors.newSingleThreadExecutor()) {
			Future<?> running = transaction.execute(tx -> {
				send.accept(first);
				Future<?> submitted = executor.submit(() -> send.accept(second));
				await().atMost(Duration.ofSeconds(10)).until(() -> submitted.isDone() || countWaitingLocks() > 0);
				return submitted;
			});
			running.get(10, TimeUnit.SECONDS);
		}
	}

	private long countWaitingLocks() {
		return jdbc.queryForObject("SELECT count(*) FROM pg_locks WHERE NOT granted", Long.class);
	}

	private long createTarget(String targetType) {
		long commentId = insertComment("댓글", false);
		insertComment("다른 댓글", false);
		jdbc.update("UPDATE posts SET comment_count = 2 WHERE id = ?", postId);
		return targetType.equals("POST") ? postId : commentId;
	}

	private void reportByUsers(int reporterCount, String targetType, long targetId) throws Exception {
		for (int i = 0; i < reporterCount; i++) {
			report(REPORTER + i, targetType, targetId);
		}
	}

	private void report(long reporterId, String targetType, long targetId) throws Exception {
		expect(reportRequest(reporterId, targetType, targetId), 200, "{}");
	}

	private MockHttpServletRequestBuilder reportRequest(long reporterId, String targetType, long targetId) {
		return post("/api/reports").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", reporterId)
			.content("{\"targetType\": \"%s\", \"targetId\": %d, \"reason\": \"SPAM\"}".formatted(targetType,
					targetId));
	}

	private MockHttpServletRequestBuilder asAdmin(MockHttpServletRequestBuilder request) {
		return request.sessionAttr(AdminSessionFilter.LOGIN_ID, LOGIN_ID);
	}

	private void expect(MockHttpServletRequestBuilder request, int status, String json) throws Exception {
		mvc.perform(request.contentType(MediaType.APPLICATION_JSON))
			.andExpect(status().is(status))
			.andExpect(content().json(json, JsonCompareMode.STRICT));
	}

	private void expectPage(String query, List<Long> ids, Long nextCursor) throws Exception {
		mvc.perform(asAdmin(get("/admin/reports" + query)))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.reports[*].id", equalTo(ids.stream().map(Long::intValue).toList())))
			.andExpect(jsonPath("$.nextCursor").value(nextCursor == null ? null : nextCursor.intValue()));
	}

	private String report(long id, String targetType, long targetId, String textJson, boolean hidden,
			boolean deleted) {
		return """
				{"id": %d, "reporterId": %d, "targetType": "%s", "targetId": %d, "reason": "SPAM", "status": "OPEN",
				 "createdAt": 1766448000, "targetText": %s, "targetHidden": %b, "targetDeleted": %b}
				""".formatted(id, REPORTER, targetType, targetId, textJson, hidden, deleted);
	}

	private long insertReport(long reporterId, String targetType, long targetId) {
		return jdbc.queryForObject("""
				INSERT INTO reports (reporter_id, target_type, target_id, reason, created_at)
				VALUES (?, ?, ?, 'SPAM', to_timestamp(1766448000.9)) RETURNING id
				""", Long.class, reporterId, targetType, targetId);
	}

	private long insertTextCard(String caption, boolean hidden) {
		return jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption, is_hidden)
				VALUES (?, 'TEXT_CARD', 'MINT', ?, ?) RETURNING id
				""", Long.class, AUTHOR, caption, hidden);
	}

	private long insertComment(String text, boolean hidden) {
		return jdbc.queryForObject(
				"INSERT INTO comments (post_id, author_id, content, is_hidden) VALUES (?, ?, ?, ?) RETURNING id",
				Long.class, postId, AUTHOR, text, hidden);
	}

	private long insertAdmin(String loginId) {
		return jdbc.queryForObject("INSERT INTO admin_accounts (login_id, password_hash) VALUES (?, 'x') RETURNING id",
				Long.class, loginId);
	}

	private List<Map<String, Object>> reports() {
		return jdbc.queryForList("SELECT * FROM reports ORDER BY id");
	}

	private String statusOf(long reportId) {
		return jdbc.queryForObject("SELECT status FROM reports WHERE id = ?", String.class, reportId);
	}

	private List<String> statuses() {
		return jdbc.queryForList("SELECT status FROM reports ORDER BY id", String.class);
	}

	private long latestReportId() {
		return jdbc.queryForObject("SELECT max(id) FROM reports", Long.class);
	}

	private String table(String targetType) {
		return targetType.equals("POST") ? "posts" : "comments";
	}

	private boolean isHidden(String targetType, long targetId) {
		return jdbc.queryForObject("SELECT is_hidden FROM " + table(targetType) + " WHERE id = ?", Boolean.class,
				targetId);
	}

	private int commentCount() {
		return jdbc.queryForObject("SELECT comment_count FROM posts WHERE id = ?", Integer.class, postId);
	}

}
