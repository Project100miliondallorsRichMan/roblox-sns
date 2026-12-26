package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.net.URI;
import java.util.List;
import java.util.Map;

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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class AdminManageTests {

	private static final long USER_ID = 5_000_000_000L;

	private static final String USER_PATH = "/admin/users/" + USER_ID;

	private static final String SUSPEND = "{\"status\": \"SUSPENDED\"}";

	private static final String ACTIVATE = "{\"status\": \"ACTIVE\"}";

	private static final String UNHIDE = "{\"hidden\": false}";

	private static final String NOT_FOUND = "{\"code\": \"NOT_FOUND\"}";

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private long hiddenPostId;

	private long otherPostId;

	@BeforeEach
	void createUserAndHiddenPosts() {
		jdbc.update("DELETE FROM users");
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, 'blox_minsu', 'minsu_01')",
				USER_ID);
		hiddenPostId = insertHiddenPost();
		otherPostId = insertHiddenPost();
	}

	@Test
	void requiresSessionForEveryApi() throws Exception {
		String unauthorized = "{\"code\": \"UNAUTHORIZED\"}";
		expect(get("/admin/users/minsu_01"), 401, unauthorized);
		expect(get("/admin/users/blox_minsu"), 401, unauthorized);
		expect(patch(USER_PATH).content(SUSPEND), 401, unauthorized);
		expect(patch(postPath()).content(UNHIDE), 401, unauthorized);
		expect(delete(postPath()), 401, unauthorized);
		assertThat(userStatus()).isEqualTo("ACTIVE");
		assertThat(posts()).containsExactly(Map.entry(hiddenPostId, true), Map.entry(otherPostId, true));

		expect(asAdmin(get("/admin/users/minsu_01")), 200, user("\"minsu_01\"", "ACTIVE"));
		expect(asAdmin(patch(USER_PATH).content(SUSPEND)), 200, user("\"minsu_01\"", "SUSPENDED"));
		expect(asAdmin(patch(postPath()).content(UNHIDE)), 200, "{}");
		expect(asAdmin(delete(postPath())), 200, "{}");
	}

	@Test
	void suspendsAndReactivatesOnlyTheTargetUser() throws Exception {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username) VALUES (1, 'other')");

		for (int i = 0; i < 2; i++) {
			expect(asAdmin(patch(USER_PATH).content(SUSPEND)), 200, user("\"minsu_01\"", "SUSPENDED"));
		}
		expect(asAdmin(get("/admin/users/minsu_01")), 200, user("\"minsu_01\"", "SUSPENDED"));
		expect(changeBio(), 403, "{\"code\": \"ACCOUNT_SUSPENDED\"}");
		assertThat(jdbc.queryForObject("SELECT status FROM users WHERE roblox_user_id = 1", String.class))
			.isEqualTo("ACTIVE");

		for (int i = 0; i < 2; i++) {
			expect(asAdmin(patch(USER_PATH).content(ACTIVATE)), 200, user("\"minsu_01\"", "ACTIVE"));
		}
		expect(changeBio(), 200, "{\"handle\": \"minsu_01\", \"bio\": \"hello\", \"border\": null}");

		jdbc.update("UPDATE users SET handle = NULL");
		expect(asAdmin(patch(USER_PATH).content(SUSPEND)), 200, user("null", "SUSPENDED"));
		expect(asAdmin(get("/admin/users/minsu_01")), 404, NOT_FOUND);
		expect(asAdmin(patch("/admin/users/2").content(SUSPEND)), 404, NOT_FOUND);
	}

	@Test
	void findsUserByHandleIgnoringCase() throws Exception {
		expect(asAdmin(get("/admin/users/MINSU_01")), 200, user("\"minsu_01\"", "ACTIVE"));
	}

	@Test
	void findsAndSuspendsUserWithoutHandleByUsernameIgnoringCase() throws Exception {
		insertNewerUserWithoutHandle("Blox_Jiwoo");

		expect(asAdmin(get("/admin/users/bLOX_jIWOO")), 200, newerUser("Blox_Jiwoo", "ACTIVE"));
		expect(asAdmin(patch("/admin/users/1").content(SUSPEND)), 200, newerUser("Blox_Jiwoo", "SUSPENDED"));
		expect(asAdmin(get("/admin/users/blox_jiwoo")), 200, newerUser("Blox_Jiwoo", "SUSPENDED"));
		assertThat(userStatus()).isEqualTo("ACTIVE");
	}

	@Test
	void prefersHandleOverUsernameOfAnotherUser() throws Exception {
		insertNewerUserWithoutHandle("Minsu_01");
		expect(asAdmin(get("/admin/users/Minsu_01")), 200, user("\"minsu_01\"", "ACTIVE"));
	}

	@Test
	void findsNewestUserWhenUsernamesAreEqual() throws Exception {
		insertNewerUserWithoutHandle("BLOX_MINSU");
		expect(asAdmin(get("/admin/users/blox_minsu")), 200, newerUser("BLOX_MINSU", "ACTIVE"));
	}

	@Test
	void doesNotFindUserByPartOfHandleOrUsername() throws Exception {
		for (String part : List.of("minsu", "minsu_0", "blox", "blox_mins", "blox_minsu1", "blox%25", "minsu.01")) {
			expect(asAdmin(get(URI.create("/admin/users/" + part))), 404, NOT_FOUND);
		}
		expect(asAdmin(get("/admin/users/blox_minsu")), 200, user("\"minsu_01\"", "ACTIVE"));
	}

	@Test
	void unhidesOnlyTheTargetPost() throws Exception {
		for (int i = 0; i < 2; i++) {
			expect(asAdmin(patch(postPath()).content(UNHIDE)), 200, "{}");
			assertThat(posts()).containsExactly(Map.entry(hiddenPostId, false), Map.entry(otherPostId, true));
		}
		expect(asAdmin(patch("/admin/posts/0").content(UNHIDE)), 404, NOT_FOUND);
	}

	@Test
	void deletesOnlyTheTargetPost() throws Exception {
		expect(asAdmin(delete(postPath())), 200, "{}");
		assertThat(posts()).containsExactly(Map.entry(otherPostId, true));
		expect(asAdmin(delete(postPath())), 404, NOT_FOUND);
	}

	@Test
	void rejectsInvalidStatusAndHiddenValues() throws Exception {
		String invalid = "{\"code\": \"INVALID_REQUEST\"}";
		for (String body : List.of("{\"status\": \"BANNED\"}", "{\"status\": \"suspended\"}", "{}")) {
			expect(asAdmin(patch(USER_PATH).content(body)), 400, invalid);
		}
		for (String body : List.of("{\"hidden\": true}", "{\"hidden\": null}", "{}")) {
			expect(asAdmin(patch(postPath()).content(body)), 400, invalid);
		}
		assertThat(userStatus()).isEqualTo("ACTIVE");
		assertThat(posts()).containsExactly(Map.entry(hiddenPostId, true), Map.entry(otherPostId, true));
	}

	private MockHttpServletRequestBuilder asAdmin(MockHttpServletRequestBuilder request) {
		return request.sessionAttr(AdminSessionFilter.LOGIN_ID, "admin");
	}

	private MockHttpServletRequestBuilder changeBio() {
		return patch("/api/users/me/profile").header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", USER_ID)
			.content("{\"bio\": \"hello\"}");
	}

	private void expect(MockHttpServletRequestBuilder request, int status, String json) throws Exception {
		mvc.perform(request.contentType(MediaType.APPLICATION_JSON))
			.andExpect(status().is(status))
			.andExpect(content().json(json, JsonCompareMode.STRICT));
	}

	private String user(String handleJson, String status) {
		return "{\"userId\": %d, \"username\": \"blox_minsu\", \"handle\": %s, \"status\": \"%s\"}".formatted(USER_ID,
				handleJson, status);
	}

	private String newerUser(String username, String status) {
		return "{\"userId\": 1, \"username\": \"%s\", \"handle\": null, \"status\": \"%s\"}".formatted(username, status);
	}

	private void insertNewerUserWithoutHandle(String username) {
		jdbc.update("""
				INSERT INTO users (roblox_user_id, roblox_username, created_at)
				VALUES (1, ?, now() + interval '1 day')
				""", username);
	}

	private String postPath() {
		return "/admin/posts/" + hiddenPostId;
	}

	private long insertHiddenPost() {
		return jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption, is_hidden)
				VALUES (?, 'TEXT_CARD', 'MINT', 'caption', true) RETURNING id
				""", Long.class, USER_ID);
	}

	private String userStatus() {
		return jdbc.queryForObject("SELECT status FROM users WHERE roblox_user_id = ?", String.class, USER_ID);
	}

	private List<Map.Entry<Long, Boolean>> posts() {
		return jdbc.query("SELECT id, is_hidden FROM posts ORDER BY id",
				(rs, row) -> Map.entry(rs.getLong("id"), rs.getBoolean("is_hidden")));
	}

}
