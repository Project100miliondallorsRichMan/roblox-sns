package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.containsInAnyOrder;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
class UserSyncTests {

	private static final long USER_ID = 5_000_000_000L;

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
	void rejectsMissingOrWrongSecretWithoutSavingUser() throws Exception {
		expectUnauthorized(syncRequest("minsu"));
		expectUnauthorized(syncRequest("minsu").header("X-Server-Secret", serverSecret + "x"));

		assertThat(jdbc.queryForObject("SELECT count(*) FROM users", Long.class)).isZero();
	}

	@Test
	void returnsNullHandleAndNoHiddenUsersForNewUser() throws Exception {
		sync("minsu").andExpect(content().json("""
				{"handle": null, "hiddenUserIds": []}
				""", JsonCompareMode.STRICT));
	}

	@Test
	void updatesOnlyUsernameWhenSameUserReturns() throws Exception {
		sync("before");
		sync("after");

		assertThat(jdbc.queryForList("SELECT roblox_username FROM users", String.class)).containsExactly("after");
	}

	@Test
	void returnsSavedHandle() throws Exception {
		insertUser(USER_ID, "minsu_01");

		sync("minsu").andExpect(jsonPath("$.handle").value("minsu_01"));
	}

	@Test
	void returnsBlockedAndBlockingUsersOnce() throws Exception {
		insertUser(USER_ID, null);
		for (long id = 1; id <= 4; id++) {
			insertUser(id, null);
		}
		insertBlock(USER_ID, 1);
		insertBlock(2, USER_ID);
		insertBlock(USER_ID, 3);
		insertBlock(3, USER_ID);
		insertBlock(1, 4);

		sync("minsu").andExpect(jsonPath("$.hiddenUserIds", containsInAnyOrder(1, 2, 3)));
	}

	private ResultActions sync(String username) throws Exception {
		return mvc.perform(syncRequest(username).header("X-Server-Secret", serverSecret)).andExpect(status().isOk());
	}

	private void expectUnauthorized(MockHttpServletRequestBuilder request) throws Exception {
		mvc.perform(request)
			.andExpect(status().isUnauthorized())
			.andExpect(content().json("""
					{"code": "UNAUTHORIZED"}
					""", JsonCompareMode.STRICT));
	}

	private MockHttpServletRequestBuilder syncRequest(String username) {
		return post("/api/users/sync").header("X-Roblox-User-Id", USER_ID)
			.contentType(MediaType.APPLICATION_JSON)
			.content("""
					{"username": "%s", "displayName": "민수"}
					""".formatted(username));
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, ?, ?)", id, "user" + id,
				handle);
	}

	private void insertBlock(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

}
