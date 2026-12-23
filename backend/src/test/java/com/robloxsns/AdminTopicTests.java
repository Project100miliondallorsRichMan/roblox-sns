package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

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
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.support.TransactionTemplate;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class AdminTopicTests {

	private static final LocalDate DATE = LocalDate.of(2020, 2, 29);

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Autowired
	private TransactionTemplate transaction;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@BeforeEach
	void deleteTopics() {
		jdbc.update("DELETE FROM daily_topics");
	}

	@Test
	void requiresAdminSession() throws Exception {
		String body = body(DATE, "초록색 코디");

		expectError(mvc.perform(topic(body)), 401, "UNAUTHORIZED");
		expectError(mvc.perform(topic(body).header("X-Server-Secret", serverSecret)), 401, "UNAUTHORIZED");
		assertThat(topics()).isEmpty();

		create(body).andExpect(status().isOk());
	}

	@Test
	void savesStrippedTitleAndServesTodaysTopic() throws Exception {
		LocalDate today = LocalDate.now(ZoneOffset.UTC);

		expectSaved(create(body(DATE, "지난 주제")), DATE, "지난 주제");
		expectSaved(create(body(today, " \u3000초록색 코디\\n ")), today, "초록색 코디");

		mvc.perform(get("/api/topics/today").header("X-Server-Secret", serverSecret))
			.andExpect(status().isOk())
			.andExpect(content().json("{\"topic\": {\"id\": %d, \"title\": \"초록색 코디\"}}".formatted(idOf(today)),
					JsonCompareMode.STRICT));
	}

	@Test
	void keepsFirstTopicWhenDateIsTaken() throws Exception {
		create(body(DATE, "첫 주제")).andExpect(status().isOk());
		List<Map<String, Object>> before = topics();

		expectError(create(body(DATE, "둘째 주제")), 409, "TOPIC_EXISTS");

		assertThat(topics()).hasSize(1).isEqualTo(before);
	}

	@Test
	void savesOnlyOneOfConcurrentRequests() throws Exception {
		try (ExecutorService executor = Executors.newFixedThreadPool(2)) {
			List<Future<Integer>> responses = transaction.execute(status -> {
				jdbc.execute("LOCK TABLE daily_topics IN SHARE MODE");
				List<Future<Integer>> pending = List.of(executor.submit(() -> statusOf("first")),
						executor.submit(() -> statusOf("second")));
				waitForTwoBlockedRequests();
				return pending;
			});
			int first = responses.get(0).get(10, TimeUnit.SECONDS);
			int second = responses.get(1).get(10, TimeUnit.SECONDS);

			assertThat(List.of(first, second)).containsExactlyInAnyOrder(200, 409);
			assertThat(topics()).singleElement()
				.satisfies(topic -> assertThat(topic).containsEntry("title", first == 200 ? "first" : "second"));
		}
	}

	@ParameterizedTest
	@ValueSource(strings = { "null", "\"\"", "\" \\n\\u3000\"", "\"\\u0000주제\"", "\"주\\u0000제\"" })
	void rejectsInvalidTitle(String title) throws Exception {
		expectInvalid("{\"topicDate\": \"2020-02-29\", \"title\": %s}".formatted(title));
	}

	@Test
	void limitsTitleToHundredCodePoints() throws Exception {
		expectInvalid(body(DATE, "가".repeat(101)));
		expectSaved(create(body(DATE, " " + "😀".repeat(100) + " ")), DATE, "😀".repeat(100));
	}

	@ParameterizedTest
	@ValueSource(strings = { "null", "\"\"", "\"2026-02-30\"", "\"2026/12/24\"", "\"2026-12-24T10:00:00\"",
			"\"2026-12-24T10:00:00Z\"", "20261224" })
	void rejectsInvalidDate(String date) throws Exception {
		expectInvalid("{\"topicDate\": %s, \"title\": \"주제\"}".formatted(date));
	}

	@Test
	void rejectsMissingFields() throws Exception {
		expectInvalid("{\"title\": \"주제\"}");
		expectInvalid("{\"topicDate\": \"2020-02-29\"}");
	}

	private MockHttpServletRequestBuilder topic(String json) {
		return post("/admin/topics").contentType(MediaType.APPLICATION_JSON).content(json);
	}

	private ResultActions create(String json) throws Exception {
		return mvc.perform(topic(json).sessionAttr(AdminSessionFilter.LOGIN_ID, "admin"));
	}

	private int statusOf(String title) throws Exception {
		return create(body(DATE, title)).andReturn().getResponse().getStatus();
	}

	private String body(LocalDate date, String title) {
		return "{\"topicDate\": \"%s\", \"title\": \"%s\"}".formatted(date, title);
	}

	private void expectSaved(ResultActions result, LocalDate date, String title) throws Exception {
		assertThat(jdbc.queryForObject("SELECT title FROM daily_topics WHERE topic_date = ?", String.class, date))
			.isEqualTo(title);
		result.andExpect(status().isOk())
			.andExpect(content().json("{\"id\": %d, \"topicDate\": \"%s\", \"title\": \"%s\"}".formatted(idOf(date),
					date, title), JsonCompareMode.STRICT));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private void expectInvalid(String json) throws Exception {
		expectError(create(json), 400, "INVALID_REQUEST");
		assertThat(topics()).isEmpty();
	}

	private long idOf(LocalDate date) {
		return jdbc.queryForObject("SELECT id FROM daily_topics WHERE topic_date = ?", Long.class, date);
	}

	private List<Map<String, Object>> topics() {
		return jdbc.queryForList("SELECT id, topic_date, title FROM daily_topics");
	}

	private void waitForTwoBlockedRequests() {
		long deadline = System.nanoTime() + 10_000_000_000L;
		long blocked = 0;
		while (blocked < 2 && System.nanoTime() < deadline) {
			blocked = jdbc.queryForObject("SELECT count(DISTINCT pid) FROM pg_locks WHERE NOT granted", Long.class);
		}
		assertThat(blocked).isEqualTo(2);
	}

}
