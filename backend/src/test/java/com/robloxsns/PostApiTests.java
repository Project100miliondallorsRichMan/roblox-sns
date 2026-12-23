package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.transaction.support.TransactionTemplate;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class PostApiTests {

	private static final long USER_ID = 5_000_000_000L;

	private static final long OTHER_USER_ID = 5_000_000_001L;

	private static final String OUTFIT = """
			{"scales": {"HeightScale": 1, "BodyTypeScale": 0.3}, "colors": {"HeadColor": "F5CD30"},
			"accessories": [{"assetId": 5000000000, "type": "Hat", "isLayered": false, "order": null}]}""";

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Autowired
	private TransactionTemplate transaction;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private LocalDate today;

	@BeforeEach
	void resetUsersAndTopics() {
		today = LocalDate.now(ZoneOffset.UTC);
		deleteUsersAndTopics();
	}

	@AfterEach
	void deleteUsersAndTopics() {
		jdbc.update("DELETE FROM users");
		jdbc.update("DELETE FROM daily_topics");
	}

	@Test
	void returnsSavedOutfitAndTextCard() throws Exception {
		insertUser(USER_ID, "minsu_01", "ACTIVE");

		expectSaved(create(body("OUTFIT", OUTFIT, "null", "null")), "OUTFIT", OUTFIT, "null", "null", null);
		expectSaved(create(textCard("오늘은 초록")), "TEXT_CARD", "null", "\"MINT\"", "\"오늘은 초록\"", null);
		endCooldown();
		expectSaved(create(body("OUTFIT", OUTFIT, "null", "\"코디 설명\"")), "OUTFIT", OUTFIT, "null", "\"코디 설명\"",
				null);

		assertThat(jdbc.queryForObject("SELECT count(*) FROM posts WHERE outfit_data = ?::jsonb", Long.class, OUTFIT))
			.isEqualTo(2);
	}

	@Test
	void savesTodaysAndPastTopic() throws Exception {
		insertUser(USER_ID, "minsu_01", "ACTIVE");
		for (long topicId : List.of(insertTopic(today), insertTopic(today.minusDays(1)))) {
			expectSaved(create(withTopic(body("OUTFIT", OUTFIT, "null", "null"), topicId)), "OUTFIT", OUTFIT, "null",
					"null", topicId);
			expectSaved(create(withTopic(textCard("오늘은 초록"), topicId)), "TEXT_CARD", "null", "\"MINT\"",
					"\"오늘은 초록\"", topicId);
			endCooldown();
			assertThat(jdbc.queryForList("SELECT post_type FROM posts WHERE topic_id = ? ORDER BY id", String.class,
					topicId))
				.containsExactly("OUTFIT", "TEXT_CARD");
		}
	}

	@Test
	void rejectsMissingAndFutureTopicWithoutSaving() throws Exception {
		insertUser(USER_ID, "minsu_01", "ACTIVE");
		long tomorrow = insertTopic(today.plusDays(1));

		for (long topicId : List.of(tomorrow, tomorrow + 1)) {
			expectError(create(withTopic(textCard("a"), topicId)), 400, "INVALID_REQUEST");
		}

		assertThat(countPosts()).isZero();
		assertThat(findCooldownStart()).containsEntry("last_text_submitted_at", null);
	}

	@Test
	void usesUtcDateRegardlessOfDatabaseTimeZone() {
		insertUser(USER_ID, "minsu_01", "ACTIVE");
		String withToday = withTopic(body("OUTFIT", OUTFIT, "null", "null"), insertTopic(today));
		String withTomorrow = withTopic(body("OUTFIT", OUTFIT, "null", "null"), insertTopic(today.plusDays(1)));

		for (String zone : List.of("Pacific/Kiritimati", "Etc/GMT+12")) {
			transaction.executeWithoutResult(status -> {
				status.setRollbackOnly();
				jdbc.execute("SET LOCAL TIME ZONE '" + zone + "'");
				assertThat(createdStatus(withToday)).as(zone).isEqualTo(200);
				assertThat(createdStatus(withTomorrow)).as(zone).isEqualTo(400);
			});
		}
	}

	@Test
	void listsNewPostUnderItsTopic() throws Exception {
		insertUser(USER_ID, "minsu_01", "ACTIVE");
		long topicId = insertTopic(today);
		create(withTopic(textCard("참여"), topicId)).andExpect(status().isOk());
		create(body("OUTFIT", OUTFIT, "null", "null")).andExpect(status().isOk());

		mvc.perform(get("/api/posts?tab=ALL&topicId={id}", topicId).header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", USER_ID))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.posts.length()").value(1))
			.andExpect(jsonPath("$.posts[0].caption").value("참여"))
			.andExpect(jsonPath("$.posts[0].topicId").value(topicId));
	}

	@Test
	void savesOnlyOneOfTwoConcurrentTexts() throws Exception {
		insertUser(USER_ID, "minsu_01", "ACTIVE");
		try (ExecutorService executor = Executors.newFixedThreadPool(2)) {
			List<Future<ResultActions>> requests = transaction.execute(status -> {
				jdbc.queryForList("SELECT 1 FROM users WHERE roblox_user_id = ? FOR UPDATE", USER_ID);
				List<Future<ResultActions>> submitted = List.of(executor.submit(() -> create(textCard("first"))),
						executor.submit(() -> create(textCard("second"))));
				waitForTwoBlockedRequests();
				return submitted;
			});
			Future<ResultActions> first = requests.get(0);
			Future<ResultActions> second = requests.get(1);

			boolean firstSaved = first.get().andReturn().getResponse().getStatus() == 200;
			(firstSaved ? first : second).get().andExpect(status().isOk());
			expectError((firstSaved ? second : first).get(), 429, "TEXT_COOLDOWN");
			assertThat(jdbc.queryForList("SELECT caption FROM posts", String.class))
				.containsExactly(firstSaved ? "first" : "second");
		}
	}

	@Test
	void startsCooldownOnlyWhenTextIsSaved() throws Exception {
		insertUser(USER_ID, "minsu_01", "ACTIVE");
		jdbc.execute("ALTER TABLE posts ADD CONSTRAINT reject_all_posts CHECK (false)");
		try {
			assertThatThrownBy(() -> create(textCard("first")))
				.hasCauseInstanceOf(DataIntegrityViolationException.class);
		}
		finally {
			jdbc.execute("ALTER TABLE posts DROP CONSTRAINT reject_all_posts");
		}
		assertThat(countPosts()).isZero();
		assertThat(findCooldownStart()).containsEntry("last_text_submitted_at", null);

		create(body("OUTFIT", OUTFIT, "null", "null")).andExpect(status().isOk());
		assertThat(findCooldownStart()).containsEntry("last_text_submitted_at", null);

		create(textCard("first")).andExpect(status().isOk());
		Map<String, Object> started = findCooldownStart();
		assertThat(started).doesNotContainValue(null);

		expectError(create(textCard("second")), 429, "TEXT_COOLDOWN");
		create(body("OUTFIT", OUTFIT, "null", "null")).andExpect(status().isOk());
		assertThat(findCooldownStart()).isEqualTo(started);
		assertThat(countPosts()).isEqualTo(3);
	}

	@Test
	void deletesOnlyOwnPost() throws Exception {
		insertUser(USER_ID, "minsu_01", "ACTIVE");
		insertUser(OTHER_USER_ID, "other", "ACTIVE");
		create(textCard("mine")).andExpect(status().isOk());
		long postId = jdbc.queryForObject("SELECT id FROM posts", Long.class);

		expectError(remove(OTHER_USER_ID, postId), 404, "NOT_FOUND");
		expectError(remove(OTHER_USER_ID + 1, postId), 404, "USER_NOT_FOUND");
		assertThat(countPosts()).isEqualTo(1);

		remove(USER_ID, postId).andExpect(status().isOk()).andExpect(content().json("{}", JsonCompareMode.STRICT));
		assertThat(countPosts()).isZero();
		expectError(remove(USER_ID, postId), 404, "NOT_FOUND");
	}

	@Test
	void rejectsInvalidRequestAndDisallowedAuthor() throws Exception {
		for (String invalid : List.of(body("VIDEO", "null", "\"MINT\"", "\"a\""),
				body("OUTFIT", "null", "null", "\"a\""), body("OUTFIT", "[]", "null", "\"a\""),
				body("OUTFIT", "{\"name\": \"a\\u0000\"}", "null", "null"),
				body("OUTFIT", OUTFIT, "\"MINT\"", "\"a\""), body("TEXT_CARD", OUTFIT, "\"MINT\"", "\"a\""),
				body("TEXT_CARD", "null", "\"PINK\"", "\"a\""), body("TEXT_CARD", "null", "null", "\"a\""), "{}",
				"{\"type\": \"TEXT_CARD\", \"bgPreset\": \"MINT\", \"caption\": \"a\", \"topicId\": 7}")) {
			expectError(create(invalid), 400, "INVALID_REQUEST");
		}
		for (String invalid : List.of("null", "\"\"", "\" \\n \"", "\"a\\u0000b\"", "\"" + "😀".repeat(151) + "\"")) {
			expectError(create(body("TEXT_CARD", "null", "\"MINT\"", invalid)), 400, "INVALID_TEXT");
		}
		expectError(create(body("OUTFIT", OUTFIT, "null", "\"\"")), 400, "INVALID_TEXT");
		expectError(create(textCard("a")), 404, "USER_NOT_FOUND");

		insertUser(USER_ID, null, "ACTIVE");
		expectError(create(textCard("a")), 400, "INVALID_REQUEST");
		jdbc.update("UPDATE users SET handle = 'minsu_01', status = 'SUSPENDED'");
		expectError(create(textCard("a")), 403, "ACCOUNT_SUSPENDED");
		assertThat(countPosts()).isZero();

		jdbc.update("UPDATE users SET status = 'ACTIVE'");
		create(textCard("😀".repeat(150))).andExpect(status().isOk());
	}

	private void waitForTwoBlockedRequests() {
		long deadline = System.nanoTime() + 10_000_000_000L;
		long blocked = 0;
		while (blocked < 2 && System.nanoTime() < deadline) {
			blocked = jdbc.queryForObject("SELECT count(DISTINCT pid) FROM pg_locks WHERE NOT granted", Long.class);
		}
		assertThat(blocked).isEqualTo(2);
	}

	private void expectSaved(ResultActions result, String type, String outfit, String bgPreset, String caption,
			Long topicId) throws Exception {
		Map<String, Object> saved = jdbc.queryForMap(
				"SELECT id, floor(extract(epoch FROM created_at))::bigint AS created FROM posts ORDER BY id DESC LIMIT 1");
		result.andExpect(status().isOk()).andExpect(content().json("""
				{"id": %s, "authorId": %d, "authorHandle": "minsu_01", "type": "%s", "outfit": %s, "bgPreset": %s,
				"caption": %s, "topicId": %s, "likeCount": 0, "commentCount": 0, "createdAt": %s}
				""".formatted(saved.get("id"), USER_ID, type, outfit, bgPreset, caption, topicId,
				saved.get("created")),
				JsonCompareMode.STRICT));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private String textCard(String caption) {
		return body("TEXT_CARD", "null", "\"MINT\"", "\"" + caption + "\"");
	}

	private String body(String type, String outfit, String bgPreset, String caption) {
		return "{\"type\": \"%s\", \"outfit\": %s, \"bgPreset\": %s, \"caption\": %s, \"topicId\": null}"
			.formatted(type, outfit, bgPreset, caption);
	}

	private String withTopic(String json, long topicId) {
		return json.replace("\"topicId\": null", "\"topicId\": " + topicId);
	}

	private int createdStatus(String json) {
		try {
			return create(json).andReturn().getResponse().getStatus();
		}
		catch (Exception exception) {
			throw new IllegalStateException(exception);
		}
	}

	private ResultActions create(String json) throws Exception {
		return mvc.perform(post("/api/posts").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", USER_ID)
			.contentType(MediaType.APPLICATION_JSON)
			.content(json));
	}

	private ResultActions remove(long userId, long postId) throws Exception {
		return mvc.perform(delete("/api/posts/{id}", postId).header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", userId));
	}

	private void insertUser(long id, String handle, String status) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle, status) VALUES (?, 'user', ?, ?)", id,
				handle, status);
	}

	private long insertTopic(LocalDate date) {
		return jdbc.queryForObject("INSERT INTO daily_topics (topic_date, title) VALUES (?, '주제') RETURNING id",
				Long.class, date);
	}

	private void endCooldown() {
		jdbc.update("UPDATE users SET last_text_submitted_at = now() - interval '61 seconds'");
	}

	private Map<String, Object> findCooldownStart() {
		return jdbc.queryForMap("SELECT last_text_submitted_at FROM users WHERE roblox_user_id = ?", USER_ID);
	}

	private long countPosts() {
		return jdbc.queryForObject("SELECT count(*) FROM posts", Long.class);
	}

}
