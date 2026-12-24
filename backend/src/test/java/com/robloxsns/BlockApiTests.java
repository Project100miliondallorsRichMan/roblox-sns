package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.awaitility.Awaitility.await;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import java.util.List;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.stream.LongStream;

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
import org.springframework.transaction.support.TransactionTemplate;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class BlockApiTests {

	private static final long USER_ID = 5_000_000_000L;

	private static final long TARGET_ID = 5_000_000_001L;

	private static final long OTHER_ID = 5_000_000_002L;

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
	void deletesFollowsInBothDirectionsWhenBlocked() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");
		insertUser(OTHER_ID, "ACTIVE");
		insertFollow(USER_ID, TARGET_ID);
		insertFollow(TARGET_ID, USER_ID);
		insertFollow(USER_ID, OTHER_ID);
		insertFollow(OTHER_ID, TARGET_ID);

		expectHidden(block(TARGET_ID), List.of(TARGET_ID));

		assertThat(jdbc.queryForList("SELECT follower_id || '>' || following_id FROM follows", String.class))
			.containsExactlyInAnyOrder(USER_ID + ">" + OTHER_ID, OTHER_ID + ">" + TARGET_ID);
	}

	@Test
	void returnsSameResultWhenRepeated() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");

		expectHidden(block(TARGET_ID), List.of(TARGET_ID));
		expectHidden(block(TARGET_ID), List.of(TARGET_ID));
		assertThat(findBlocks()).containsExactly(USER_ID + ">" + TARGET_ID);

		expectHidden(unblock(TARGET_ID), List.of());
		expectHidden(unblock(TARGET_ID), List.of());
		assertThat(findBlocks()).isEmpty();
	}

	@Test
	void keepsTargetHiddenAfterUnblockWhenTargetBlockedUser() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", TARGET_ID, USER_ID);

		expectHidden(block(TARGET_ID), List.of(TARGET_ID));
		expectHidden(unblock(TARGET_ID), List.of(TARGET_ID));

		assertThat(findBlocks()).containsExactly(TARGET_ID + ">" + USER_ID);
	}

	@Test
	void rejectsSelfAndUnknownUsers() throws Exception {
		expectError(block(USER_ID), 400, "INVALID_REQUEST");
		expectError(unblock(USER_ID), 400, "INVALID_REQUEST");
		expectError(block(TARGET_ID), 404, "USER_NOT_FOUND");
		expectError(unblock(TARGET_ID), 404, "USER_NOT_FOUND");

		insertUser(USER_ID, "ACTIVE");
		expectError(block(TARGET_ID), 404, "NOT_FOUND");
		expectHidden(unblock(TARGET_ID), List.of());
	}

	@Test
	void allowsSuspendedUser() throws Exception {
		insertUser(USER_ID, "SUSPENDED");
		insertUser(TARGET_ID, "ACTIVE");

		expectHidden(block(TARGET_ID), List.of(TARGET_ID));
		expectHidden(unblock(TARGET_ID), List.of());
	}

	@Test
	void leavesNoFollowWhenBlockedAndFollowedAtSameTime() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");
		CyclicBarrier start = new CyclicBarrier(2);

		try (ExecutorService executor = Executors.newFixedThreadPool(2)) {
			for (int round = 0; round < 100; round++) {
				jdbc.update("DELETE FROM user_blocks");
				Future<Integer> block = executor.submit(() -> {
					start.await(10, TimeUnit.SECONDS);
					return blockStatus(USER_ID, TARGET_ID);
				});
				Future<Integer> follow = executor.submit(() -> {
					start.await(10, TimeUnit.SECONDS);
					return statusOf(put("/api/users/{id}/follow", USER_ID), TARGET_ID);
				});

				assertThat(block.get(10, TimeUnit.SECONDS)).isEqualTo(200);
				assertThat(follow.get(10, TimeUnit.SECONDS)).isIn(200, 404);
				assertThat(findBlocks()).containsExactly(USER_ID + ">" + TARGET_ID);
				assertThat(jdbc.queryForObject("SELECT count(*) FROM follows", Long.class)).isZero();
			}
		}
	}

	@Test
	void savesBothBlocksWhenUsersBlockEachOtherAtSameTime() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");

		try (ExecutorService executor = Executors.newFixedThreadPool(2)) {
			List<Future<Integer>> responses = transaction.execute(tx -> {
				jdbc.queryForList("SELECT 1 FROM users WHERE roblox_user_id = ? FOR NO KEY UPDATE", USER_ID);
				Future<Integer> first = executor.submit(() -> blockStatus(USER_ID, TARGET_ID));
				awaitWaitingLocks(1);
				Future<Integer> second = executor.submit(() -> blockStatus(TARGET_ID, USER_ID));
				awaitWaitingLocks(2);
				return List.of(first, second);
			});

			assertThat(responses.get(0).get(10, TimeUnit.SECONDS)).isEqualTo(200);
			assertThat(responses.get(1).get(10, TimeUnit.SECONDS)).isEqualTo(200);
		}
		assertThat(findBlocks()).containsExactlyInAnyOrder(USER_ID + ">" + TARGET_ID, TARGET_ID + ">" + USER_ID);
	}

	@Test
	void listsOnlyUsersBlockedByRequester() throws Exception {
		long mutualId = OTHER_ID + 1;
		insertUser(USER_ID, "ACTIVE");
		insertUserWithHandle(TARGET_ID);
		insertUserWithHandle(OTHER_ID);
		insertUserWithHandle(mutualId);
		insertBlock(USER_ID, TARGET_ID);
		insertBlock(OTHER_ID, USER_ID);
		insertBlock(USER_ID, mutualId);
		insertBlock(mutualId, USER_ID);
		insertBlock(TARGET_ID, OTHER_ID);

		expectPage("", List.of(mutualId, TARGET_ID), null);
	}

	@Test
	void excludesBlockedUsersWithoutHandle() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		insertUser(TARGET_ID, "ACTIVE");
		insertUserWithHandle(OTHER_ID);
		insertBlock(USER_ID, TARGET_ID);
		insertBlock(USER_ID, OTHER_ID);

		expectPage("", List.of(OTHER_ID), null);
	}

	@Test
	void listsBlocksForSuspendedUser() throws Exception {
		insertUser(USER_ID, "SUSPENDED");
		insertUserWithHandle(TARGET_ID);
		insertBlock(USER_ID, TARGET_ID);

		expectPage("", List.of(TARGET_ID), null);
	}

	@Test
	void pagesBlocksFromLargestUserId() throws Exception {
		insertUser(USER_ID, "ACTIVE");
		List<Long> ids = LongStream.rangeClosed(1, 21).mapToObj(offset -> USER_ID + offset).toList();
		for (long id : ids) {
			insertUserWithHandle(id);
			insertBlock(USER_ID, id);
		}
		List<Long> descending = ids.reversed();

		expectPage("", descending.subList(0, 20), descending.get(19));
		expectPage("?cursor=" + descending.get(19), descending.subList(20, 21), null);
		expectPage("?limit=2&cursor=" + descending.get(1), descending.subList(2, 4), descending.get(3));
		expectPage("?limit=21", descending, null);
	}

	@Test
	void rejectsInvalidBlockListRequests() throws Exception {
		expectError(list(""), 404, "USER_NOT_FOUND");

		insertUser(USER_ID, "ACTIVE");
		for (String query : List.of("?limit=0", "?limit=51", "?cursor=0")) {
			expectError(list(query), 400, "INVALID_REQUEST");
		}
	}

	private ResultActions list(String query) throws Exception {
		return request(get("/api/users/me/blocks" + query));
	}

	private void expectPage(String query, List<Long> userIds, Long nextCursor) throws Exception {
		List<String> users = userIds.stream()
			.map(id -> "{\"userId\": %d, \"handle\": \"user_%d\"}".formatted(id, id))
			.toList();
		list(query).andExpect(status().isOk())
			.andExpect(content().json("{\"users\": %s, \"nextCursor\": %s}".formatted(users, nextCursor),
					JsonCompareMode.STRICT));
	}

	private void awaitWaitingLocks(long expected) {
		await().atMost(Duration.ofSeconds(10))
			.until(() -> jdbc.queryForObject("SELECT count(*) FROM pg_locks WHERE NOT granted", Long.class),
					count -> count == expected);
	}

	private int blockStatus(long userId, long targetId) throws Exception {
		return statusOf(put("/api/users/{id}/block", targetId), userId);
	}

	private int statusOf(MockHttpServletRequestBuilder request, long userId) throws Exception {
		return request(request, userId).andReturn().getResponse().getStatus();
	}

	private void expectHidden(ResultActions result, List<Long> userIds) throws Exception {
		result.andExpect(status().isOk())
			.andExpect(content().json("{\"hiddenUserIds\": %s}".formatted(userIds), JsonCompareMode.STRICT));
	}

	private void expectError(ResultActions result, int status, String code) throws Exception {
		result.andExpect(status().is(status))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

	private ResultActions block(long targetId) throws Exception {
		return request(put("/api/users/{id}/block", targetId));
	}

	private ResultActions unblock(long targetId) throws Exception {
		return request(delete("/api/users/{id}/block", targetId));
	}

	private ResultActions request(MockHttpServletRequestBuilder request) throws Exception {
		return request(request, USER_ID);
	}

	private ResultActions request(MockHttpServletRequestBuilder request, long userId) throws Exception {
		return mvc.perform(request.header("X-Server-Secret", serverSecret).header("X-Roblox-User-Id", userId));
	}

	private void insertUser(long id, String status) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, status) VALUES (?, 'user', ?)", id, status);
	}

	private void insertUserWithHandle(long id) {
		insertUser(id, "ACTIVE");
		jdbc.update("UPDATE users SET handle = ? WHERE roblox_user_id = ?", "user_" + id, id);
	}

	private void insertBlock(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

	private void insertFollow(long followerId, long followingId) {
		jdbc.update("INSERT INTO follows (follower_id, following_id) VALUES (?, ?)", followerId, followingId);
	}

	private List<String> findBlocks() {
		return jdbc.queryForList("SELECT blocker_id || '>' || blocked_id FROM user_blocks", String.class);
	}

}
