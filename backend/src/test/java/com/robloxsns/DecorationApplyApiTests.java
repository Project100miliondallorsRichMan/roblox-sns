package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class DecorationApplyApiTests {

	private static final long ME = 5_000_000_000L;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@BeforeEach
	void resetUsers() {
		deleteUsers();
		for (long id = ME; id <= ME + 4; id++) {
			jdbc.update("INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, 'user')", id);
		}
		jdbc.update("UPDATE users SET handle = 'minsu_01' WHERE roblox_user_id = ?", ME);
	}

	@AfterEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void unlocksSunsetAtFiftyPointsAndKeepsFreeBackgroundsOpen() throws Exception {
		for (String free : List.of("CORAL", "AMBER", "MINT", "SKY", "LAVENDER", "CHARCOAL")) {
			createPost(free).andExpect(status().isOk()).andExpect(jsonPath("$.bgPreset").value(free));
			jdbc.update("DELETE FROM posts");
			endCooldown();
		}

		insertPostDays(9);
		insertComments(4);
		expectPoints(49);
		expectError(createPost("SUNSET"), 403, "DECORATION_LOCKED");

		insertPostDays(10);
		jdbc.update("DELETE FROM comments");
		expectPoints(50);
		expectError(createPost("NIGHT"), 403, "DECORATION_LOCKED");
		createPost("SUNSET").andExpect(status().isOk()).andExpect(jsonPath("$.bgPreset").value("SUNSET"));
	}

	@Test
	void checksLockAfterSuspensionAndBeforeCooldown() throws Exception {
		jdbc.update("UPDATE users SET last_text_submitted_at = now() WHERE roblox_user_id = ?", ME);
		expectError(createPost("SUNSET"), 403, "DECORATION_LOCKED");

		insertPostDays(10);
		expectError(createPost("SUNSET"), 429, "TEXT_COOLDOWN");

		jdbc.update("DELETE FROM posts");
		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id = ?", ME);
		expectError(createPost("SUNSET"), 403, "ACCOUNT_SUSPENDED");
		expectError(changeProfile("{\"border\": \"SILVER\"}"), 403, "ACCOUNT_SUSPENDED");
	}

	@Test
	void savesOnlyUnlockedKnownBorderSentAlone() throws Exception {
		insertPostDays(19);
		expectError(changeProfile("{\"border\": \"SILVER\"}"), 403, "DECORATION_LOCKED");

		insertPostDays(20);
		expectPoints(100);
		expectBorder(changeProfile("{\"border\": \"SILVER\"}"), "\"SILVER\"");
		expectError(changeProfile("{\"border\": \"GOLD\"}"), 403, "DECORATION_LOCKED");
		expectError(changeProfile("{\"border\": \"BRONZE\"}"), 400, "INVALID_REQUEST");
		expectError(changeProfile("{\"border\": \"SILVER\", \"bio\": \"소개\"}"), 400, "INVALID_REQUEST");
		expectError(changeProfile("{\"border\": \"\", \"handle\": \"minsu_02\"}"), 400, "INVALID_REQUEST");
		assertThat(findBorder()).isEqualTo("SILVER");
	}

	@Test
	void clearsBorderWithoutPointsAndIgnoresCooldown() throws Exception {
		jdbc.update("UPDATE users SET border = 'GOLD' WHERE roblox_user_id = ?", ME);
		expectBorder(changeProfile("{\"border\": \"\"}"), "null");
		assertThat(findBorder()).isNull();

		insertPostDays(20);
		expectBorder(changeProfile("{\"border\": \"SILVER\"}"), "\"SILVER\"");
		changeProfile("{\"bio\": \"소개\"}").andExpect(status().isOk())
			.andExpect(content().json("{\"handle\": \"minsu_01\", \"bio\": \"소개\", \"border\": \"SILVER\"}",
					JsonCompareMode.STRICT));
		changeProfile("{\"border\": \"\"}").andExpect(status().isOk());
	}

	@Test
	void showsBorderOnProfileAndKeepsItAfterPointsDrop() throws Exception {
		findProfile().andExpect(status().isOk()).andExpect(content().json("{\"border\": null}"));

		insertPostDays(20);
		changeProfile("{\"border\": \"SILVER\"}").andExpect(status().isOk());
		jdbc.update("DELETE FROM posts");
		expectPoints(0);
		findProfile().andExpect(status().isOk()).andExpect(jsonPath("$.border").value("SILVER"));
	}

	private void insertPostDays(int days) {
		jdbc.update("DELETE FROM posts WHERE author_id = ?", ME);
		jdbc.update("""
				INSERT INTO posts (author_id, post_type, bg_preset, caption, created_at)
				SELECT ?, 'TEXT_CARD', 'MINT', '글', '2026-01-01T00:00:00Z'::timestamptz + day * interval '1 day'
				FROM generate_series(1, ?) AS day
				""", ME, days);
	}

	private void insertComments(int authors) {
		for (long author = ME + 1; author <= ME + authors; author++) {
			long postId = jdbc.queryForObject("""
					INSERT INTO posts (author_id, post_type, bg_preset, caption)
					VALUES (?, 'TEXT_CARD', 'MINT', '글') RETURNING id
					""", Long.class, author);
			jdbc.update("""
					INSERT INTO comments (post_id, author_id, content, created_at)
					VALUES (?, ?, '댓글', '2026-01-02T00:00:00Z'::timestamptz)
					""", postId, ME);
		}
	}

	private void endCooldown() {
		jdbc.update("UPDATE users SET last_text_submitted_at = now() - interval '61 seconds'");
	}

	private String findBorder() {
		return jdbc.queryForObject("SELECT border FROM users WHERE roblox_user_id = ?", String.class, ME);
	}

	private void expectPoints(int points) throws Exception {
		send(get("/api/users/me/decorations")).andExpect(jsonPath("$.points").value(points));
	}

	private void expectBorder(ResultActions result, String borderJson) throws Exception {
		result.andExpect(status().isOk())
			.andExpect(content().json("{\"handle\": \"minsu_01\", \"bio\": null, \"border\": %s}".formatted(borderJson),
					JsonCompareMode.STRICT));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private ResultActions createPost(String bgPreset) throws Exception {
		return send(post("/api/posts").contentType(MediaType.APPLICATION_JSON)
			.content("{\"type\": \"TEXT_CARD\", \"bgPreset\": \"%s\", \"caption\": \"글\"}".formatted(bgPreset)));
	}

	private ResultActions changeProfile(String json) throws Exception {
		return send(patch("/api/users/me/profile").contentType(MediaType.APPLICATION_JSON).content(json));
	}

	private ResultActions findProfile() throws Exception {
		return send(get("/api/users/minsu_01"));
	}

	private ResultActions send(MockHttpServletRequestBuilder request) throws Exception {
		return mvc.perform(request.header("X-Server-Secret", serverSecret).header("X-Roblox-User-Id", ME));
	}

}
