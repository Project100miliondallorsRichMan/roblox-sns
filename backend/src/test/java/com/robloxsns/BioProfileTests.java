package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.awaitility.Awaitility.await;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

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
import org.springframework.transaction.support.TransactionTemplate;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class BioProfileTests {

	private static final long USER_ID = 5_000_000_000L;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Autowired
	private TransactionTemplate transaction;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@BeforeEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void savesBioAndClearsItWithEmptyString() throws Exception {
		insertUser("minsu_01", "ACTIVE");

		expectSaved(request(bio("코디 기록장")), "\"minsu_01\"", "\"코디 기록장\"");
		assertThat(findUser()).containsEntry("bio", "코디 기록장").doesNotContainValue(null);

		endCooldown();
		expectSaved(request(handle("minsu_02")), "\"minsu_02\"", "\"코디 기록장\"");

		endCooldown();
		expectSaved(request(bio("")), "\"minsu_02\"", "null");
		assertThat(findUser()).containsEntry("bio", null);
	}

	@Test
	void validatesRequestBeforeLookingUpUser() throws Exception {
		for (String invalid : List.of("a".repeat(81), "😀".repeat(81), "a\\nb", "a\\rb", "a\\n", "a\\u0000b")) {
			expectError(request(bio(invalid)), 400, "INVALID_TEXT");
		}
		expectError(request("{\"handle\": \"minsu_01\", \"bio\": \"\"}"), 400, "INVALID_REQUEST");
		expectError(request(bio("hello")), 404, "USER_NOT_FOUND");

		insertUser("minsu_01", "ACTIVE");
		expectSaved(request(bio("😀".repeat(80))), "\"minsu_01\"", "\"" + "😀".repeat(80) + "\"");
	}

	@Test
	void sharesCooldownWithHandleChange() throws Exception {
		insertUser("minsu_01", "ACTIVE");
		request(bio("first")).andExpect(status().isOk());

		expectError(request(bio("second")), 429, "TEXT_COOLDOWN");
		expectError(request(handle("minsu_02")), 429, "TEXT_COOLDOWN");
		assertThat(findUser()).containsEntry("handle", "minsu_01").containsEntry("bio", "first");
	}

	@Test
	void allowsFirstHandleDuringCooldown() throws Exception {
		insertUser(null, "ACTIVE");
		expectSaved(request(bio("first")), "null", "\"first\"");

		expectSaved(request(handle("minsu_01")), "\"minsu_01\"", "\"first\"");
	}

	@Test
	void rejectsSuspendedUser() throws Exception {
		insertUser("minsu_01", "SUSPENDED");
		Map<String, Object> before = findUser();
		expectError(request(bio("hello")), 403, "ACCOUNT_SUSPENDED");
		expectError(request(handle("minsu_02")), 403, "ACCOUNT_SUSPENDED");
		assertThat(findUser()).isEqualTo(before);

		deleteUsers();
		insertUser(null, "SUSPENDED");
		expectError(request(handle("minsu_01")), 403, "ACCOUNT_SUSPENDED");
		assertThat(findUser()).containsEntry("handle", null);
	}

	@Test
	void savesOnlyOneOfTwoBiosWaitingForSameUser() throws Exception {
		insertUser("minsu_01", "ACTIVE");

		try (ExecutorService executor = Executors.newFixedThreadPool(2)) {
			List<Future<Integer>> responses = transaction.execute(tx -> {
				jdbc.queryForMap("SELECT handle FROM users WHERE roblox_user_id = ? FOR UPDATE", USER_ID);
				List<Future<Integer>> waiting = List.of(executor.submit(() -> statusOf("first")),
						executor.submit(() -> statusOf("second")));
				await().atMost(Duration.ofSeconds(10)).until(this::countWaitingLocks, count -> count == 2);
				return waiting;
			});
			int first = responses.get(0).get(10, TimeUnit.SECONDS);
			int second = responses.get(1).get(10, TimeUnit.SECONDS);

			assertThat(List.of(first, second)).containsExactlyInAnyOrder(200, 429);
			assertThat(findUser()).containsEntry("bio", first == 200 ? "first" : "second");
		}
	}

	private int statusOf(String bio) throws Exception {
		return request(bio(bio)).andReturn().getResponse().getStatus();
	}

	private long countWaitingLocks() {
		return jdbc.queryForObject("SELECT count(*) FROM pg_locks WHERE NOT granted", Long.class);
	}

	private void expectSaved(ResultActions result, String handleJson, String bioJson) throws Exception {
		result.andExpect(status().isOk())
			.andExpect(content().json("{\"handle\": %s, \"bio\": %s, \"border\": null}".formatted(handleJson, bioJson),
					JsonCompareMode.STRICT));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private String bio(String bio) {
		return "{\"bio\": \"%s\"}".formatted(bio);
	}

	private String handle(String handle) {
		return "{\"handle\": \"%s\"}".formatted(handle);
	}

	private ResultActions request(String json) throws Exception {
		return mvc.perform(patch("/api/users/me/profile").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", USER_ID)
			.contentType(MediaType.APPLICATION_JSON)
			.content(json));
	}

	private void insertUser(String handle, String status) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle, status) VALUES (?, 'user', ?, ?)",
				USER_ID, handle, status);
	}

	private void endCooldown() {
		jdbc.update("UPDATE users SET last_text_submitted_at = now() - interval '61 seconds'");
	}

	private Map<String, Object> findUser() {
		return jdbc.queryForMap("SELECT handle, bio, last_text_submitted_at FROM users WHERE roblox_user_id = ?",
				USER_ID);
	}

}
