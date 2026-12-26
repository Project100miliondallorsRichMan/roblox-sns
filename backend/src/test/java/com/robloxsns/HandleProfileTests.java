package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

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
class HandleProfileTests {

	private static final long USER_ID = 5_000_000_000L;

	private static final long OTHER_USER_ID = 5_000_000_001L;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@BeforeEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void rejectsInvalidHandleAndThenUnknownUser() throws Exception {
		for (String json : List.of("null", "\"ab\"", "\"Minsu\"", "\"minsu\\n\"", "\"" + "a".repeat(21) + "\"")) {
			expectError(requestJson(USER_ID, json), 400, "INVALID_HANDLE");
		}
		expectError(request(USER_ID, "minsu_01"), 404, "USER_NOT_FOUND");
	}

	@Test
	void allowsOneChangeAfterFirstSettingThenLimitsForThirtyDays() throws Exception {
		insertUser(USER_ID, null);

		expectSaved("first");
		assertThat(findUser(USER_ID)).containsEntry("handle_changed_at", null)
			.containsEntry("last_text_submitted_at", null);

		expectSaved("second");
		Map<String, Object> changed = findUser(USER_ID);
		assertThat(changed).doesNotContainValue(null);

		expectError(request(USER_ID, "third"), 429, "HANDLE_CHANGE_LIMIT");
		expectSaved("second");
		assertThat(findUser(USER_ID)).isEqualTo(changed);

		setTimestamps(USER_ID, "30 days", "61 seconds");
		expectSaved("third");
	}

	@Test
	void rejectsChangeWithinSixtySecondsOfOtherText() throws Exception {
		insertUser(USER_ID, "before");
		setTimestamps(USER_ID, "31 days", "30 seconds");
		expectError(request(USER_ID, "after"), 429, "TEXT_COOLDOWN");

		setTimestamps(USER_ID, "31 days", "61 seconds");
		expectSaved("after");
	}

	@Test
	void savesSameHandleForOnlyOneOfTwoConcurrentUsers() throws Exception {
		insertUser(USER_ID, null);
		insertUser(OTHER_USER_ID, null);
		CyclicBarrier start = new CyclicBarrier(2);

		try (ExecutorService executor = Executors.newFixedThreadPool(2)) {
			Future<Integer> first = executor.submit(requestAfter(start, USER_ID));
			Future<Integer> second = executor.submit(requestAfter(start, OTHER_USER_ID));

			assertThat(List.of(first.get(), second.get())).containsExactlyInAnyOrder(200, 409);
		}
		assertThat(jdbc.queryForObject("SELECT count(*) FROM users WHERE handle = 'same'", Long.class)).isEqualTo(1);
	}

	@Test
	void keepsHandleAndTimestampsWhenHandleIsTaken() throws Exception {
		insertUser(USER_ID, "mine");
		insertUser(OTHER_USER_ID, "taken");
		setTimestamps(USER_ID, "31 days", "2 minutes");
		Map<String, Object> before = findUser(USER_ID);

		expectError(request(USER_ID, "taken"), 409, "HANDLE_TAKEN");

		assertThat(findUser(USER_ID)).isEqualTo(before);
	}

	private Callable<Integer> requestAfter(CyclicBarrier start, long userId) {
		return () -> {
			start.await();
			return request(userId, "same").andReturn().getResponse().getStatus();
		};
	}

	private void expectSaved(String handle) throws Exception {
		request(USER_ID, handle).andExpect(status().isOk())
			.andExpect(content().json("{\"handle\": \"%s\", \"bio\": null, \"border\": null}".formatted(handle),
					JsonCompareMode.STRICT));
		assertThat(findUser(USER_ID)).containsEntry("handle", handle);
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private ResultActions request(long userId, String handle) throws Exception {
		return requestJson(userId, "\"" + handle + "\"");
	}

	private ResultActions requestJson(long userId, String handleJson) throws Exception {
		return mvc.perform(patch("/api/users/me/profile").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", userId)
			.contentType(MediaType.APPLICATION_JSON)
			.content("{\"handle\": %s}".formatted(handleJson)));
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, ?, ?)", id, "user" + id,
				handle);
	}

	private void setTimestamps(long id, String handleChangedAgo, String textSubmittedAgo) {
		jdbc.update("""
				UPDATE users SET handle_changed_at = now() - ?::interval, last_text_submitted_at = now() - ?::interval
				WHERE roblox_user_id = ?
				""", handleChangedAgo, textSubmittedAgo, id);
	}

	private Map<String, Object> findUser(long id) {
		return jdbc.queryForMap(
				"SELECT handle, handle_changed_at, last_text_submitted_at FROM users WHERE roblox_user_id = ?", id);
	}

}
