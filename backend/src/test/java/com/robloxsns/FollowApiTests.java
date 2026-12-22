package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class FollowApiTests {

	private static final long USER_ID = 5_000_000_000L;

	private static final long TARGET_ID = 5_000_000_001L;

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
	void savesOneRowWhenFollowedTwice() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");

		expectSuccess(follow(TARGET_ID));
		expectSuccess(follow(TARGET_ID));

		assertThat(findFollows()).containsExactly(USER_ID + ">" + TARGET_ID);
	}

	@Test
	void deletesOnlyOwnFollowWhenUnfollowedTwice() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");
		insertFollow(USER_ID, TARGET_ID);
		insertFollow(TARGET_ID, USER_ID);

		expectSuccess(unfollow(TARGET_ID));
		expectSuccess(unfollow(TARGET_ID));

		assertThat(findFollows()).containsExactly(TARGET_ID + ">" + USER_ID);
	}

	@Test
	void rejectsSelfBeforeLookingUpUser() throws Exception {
		expectError(follow(USER_ID), 400, "INVALID_REQUEST");
		expectError(unfollow(USER_ID), 400, "INVALID_REQUEST");
	}

	@Test
	void rejectsUnknownUsersAndBlocksInBothDirections() throws Exception {
		expectError(follow(TARGET_ID), 404, "USER_NOT_FOUND");
		expectError(unfollow(TARGET_ID), 404, "USER_NOT_FOUND");

		insertUser(USER_ID, "ACTIVE");
		expectError(follow(TARGET_ID), 404, "NOT_FOUND");

		insertUser(TARGET_ID, "ACTIVE");
		insertBlock(USER_ID, TARGET_ID);
		expectError(follow(TARGET_ID), 404, "NOT_FOUND");

		jdbc.update("DELETE FROM user_blocks");
		insertBlock(TARGET_ID, USER_ID);
		expectError(follow(TARGET_ID), 404, "NOT_FOUND");

		assertThat(findFollows()).isEmpty();
	}

	@Test
	void rejectsSuspendedUserBeforeLookingUpTarget() throws Exception {
		insertUser(USER_ID, "SUSPENDED");
		expectError(follow(TARGET_ID), 403, "ACCOUNT_SUSPENDED");

		insertUser(TARGET_ID, "ACTIVE");
		expectError(follow(TARGET_ID), 403, "ACCOUNT_SUSPENDED");
		assertThat(findFollows()).isEmpty();

		insertFollow(USER_ID, TARGET_ID);
		expectError(unfollow(TARGET_ID), 403, "ACCOUNT_SUSPENDED");
		assertThat(findFollows()).hasSize(1);
	}

	private void expectSuccess(ResultActions result) throws Exception {
		result.andExpect(status().isOk()).andExpect(content().json("{}", JsonCompareMode.STRICT));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private ResultActions follow(long targetId) throws Exception {
		return request(put("/api/users/{id}/follow", targetId));
	}

	private ResultActions unfollow(long targetId) throws Exception {
		return request(delete("/api/users/{id}/follow", targetId));
	}

	private ResultActions request(MockHttpServletRequestBuilder request) throws Exception {
		return mvc.perform(request.header("X-Server-Secret", serverSecret).header("X-Roblox-User-Id", USER_ID));
	}

	private void insertUser(long id, String status) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, status) VALUES (?, 'user', ?)", id, status);
	}

	private void insertBlock(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

	private void insertFollow(long followerId, long followingId) {
		jdbc.update("INSERT INTO follows (follower_id, following_id) VALUES (?, ?)", followerId, followingId);
	}

	private List<String> findFollows() {
		return jdbc.queryForList("SELECT follower_id || '>' || following_id FROM follows", String.class);
	}

}
