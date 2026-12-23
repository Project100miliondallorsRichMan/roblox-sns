package com.robloxsns;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class UserSearchApiTests {

	private static final long VIEWER = 5_000_000_000L;

	private static final long OWNER = 5_000_000_100L;

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@BeforeEach
	void insertViewerAndOwner() {
		jdbc.update("DELETE FROM users");
		insertUser(VIEWER, "viewer");
		insertUser(OWNER, "owner");
	}

	@Test
	void findsPartOfHandleInExactPrefixSimilarityOrder() throws Exception {
		insertUser(1, "aaaaaaamin");
		insertUser(2, "x_min");
		insertUser(3, "minabcdefghijk");
		insertUser(4, "min");
		insertUser(5, "other");
		insertUser(6, "y_min");

		expectJson("/api/users?query=min", """
				{"users": [{"userId": 4, "handle": "min"}, {"userId": 3, "handle": "minabcdefghijk"},
				    {"userId": 2, "handle": "x_min"}, {"userId": 6, "handle": "y_min"},
				    {"userId": 1, "handle": "aaaaaaamin"}]}
				""");
		expectJson("/api/users?query=min&limit=1", """
				{"users": [{"userId": 4, "handle": "min"}]}
				""");
	}

	@Test
	void matchesUnderscoreLiterally() throws Exception {
		insertUser(1, "xa_bx");
		insertUser(2, "xacbx");

		expectJson("/api/users?query=a_b", """
				{"users": [{"userId": 1, "handle": "xa_bx"}]}
				""");
	}

	@Test
	void hidesBlockedUsersInBothDirections() throws Exception {
		for (long id = 1; id <= 3; id++) {
			insertUser(id, "friend" + id);
			insertFollow(id, OWNER);
			insertFollow(OWNER, id);
		}
		insertBlock(VIEWER, 1);
		insertBlock(3, VIEWER);
		insertBlock(OWNER, 2);

		expectJson("/api/users?query=friend", """
				{"users": [{"userId": 2, "handle": "friend2"}]}
				""");
		String page = """
				{"users": [{"userId": 2, "handle": "friend2"}], "nextCursor": null}
				""";
		expectJson(listPath("followers"), page);
		expectJson(listPath("following"), page);
	}

	@Test
	void pagesFollowersWithoutGapsOrDuplicates() throws Exception {
		insertPagedUsers();
		for (long id = 1; id <= 6; id++) {
			insertFollow(id, OWNER);
		}
		insertFollow(OWNER, 7);

		expectTwoPages("followers");
	}

	@Test
	void pagesFollowingWithoutGapsOrDuplicates() throws Exception {
		insertPagedUsers();
		for (long id = 1; id <= 6; id++) {
			insertFollow(OWNER, id);
		}
		insertFollow(7, OWNER);

		expectTwoPages("following");
	}

	@Test
	void rejectsInvalidValues() throws Exception {
		for (String query : new String[] { "", "?query=", "?query=Min", "?query=" + "a".repeat(21),
				"?query=min&limit=51", "?query=min&limit=0" }) {
			expectError("/api/users" + query, 400, "INVALID_REQUEST");
		}
		for (String list : new String[] { "followers", "following" }) {
			for (String query : new String[] { "?cursor=0", "?limit=51", "?limit=0" }) {
				expectError(listPath(list) + query, 400, "INVALID_REQUEST");
			}
		}
	}

	@Test
	void hidesListsOfUnknownAndBlockedUsers() throws Exception {
		expectListsNotFound(999);

		insertBlock(VIEWER, OWNER);
		expectListsNotFound(OWNER);

		jdbc.update("DELETE FROM user_blocks");
		insertBlock(OWNER, VIEWER);
		expectListsNotFound(OWNER);
	}

	private void insertPagedUsers() {
		for (long id = 1; id <= 7; id++) {
			insertUser(id, id == 3 ? null : "user" + id);
		}
		insertBlock(VIEWER, 4);
	}

	private void expectTwoPages(String list) throws Exception {
		expectJson(listPath(list) + "?limit=2", """
				{"users": [{"userId": 6, "handle": "user6"}, {"userId": 5, "handle": "user5"}], "nextCursor": 5}
				""");
		expectJson(listPath(list) + "?limit=2&cursor=5", """
				{"users": [{"userId": 2, "handle": "user2"}, {"userId": 1, "handle": "user1"}], "nextCursor": null}
				""");
	}

	private void expectListsNotFound(long userId) throws Exception {
		expectError("/api/users/" + userId + "/followers", 404, "NOT_FOUND");
		expectError("/api/users/" + userId + "/following", 404, "NOT_FOUND");
	}

	private String listPath(String list) {
		return "/api/users/" + OWNER + "/" + list;
	}

	private void expectJson(String path, String json) throws Exception {
		expectResponse(path, 200, json);
	}

	private void expectError(String path, int status, String code) throws Exception {
		expectResponse(path, status, "{\"code\": \"%s\"}".formatted(code));
	}

	private void expectResponse(String path, int status, String json) throws Exception {
		mvc.perform(get(path).header("X-Server-Secret", serverSecret).header("X-Roblox-User-Id", VIEWER))
			.andExpect(status().is(status))
			.andExpect(content().json(json, JsonCompareMode.STRICT));
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, 'user', ?)", id, handle);
	}

	private void insertBlock(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

	private void insertFollow(long followerId, long followingId) {
		jdbc.update("INSERT INTO follows (follower_id, following_id) VALUES (?, ?)", followerId, followingId);
	}

}
