package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.core.JdbcTemplate;

@SpringBootTest
@Import(PostgresTestConfiguration.class)
class DatabaseSchemaTests {

	@Autowired
	private JdbcTemplate jdbc;

	@BeforeEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void createsBothTablesInEmptyDatabase() {
		assertThat(jdbc.queryForList(
				"SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'", String.class))
			.contains("users", "user_blocks");
	}

	@Test
	void savesMultipleUsersWithoutHandle() {
		insertUser(1, null);
		insertUser(2, null);

		assertThat(jdbc.queryForObject("SELECT count(*) FROM users WHERE handle IS NULL", Long.class)).isEqualTo(2);
	}

	@Test
	void rejectsDuplicateHandle() {
		insertUser(1, "same");

		assertThatThrownBy(() -> insertUser(2, "same")).isInstanceOf(DuplicateKeyException.class)
			.hasMessageContaining("users_handle_key");
	}

	@Test
	void rejectsDuplicateBlockAndSelfBlock() {
		insertUser(1, null);
		insertUser(2, null);
		insertBlock(1, 2);

		assertThatThrownBy(() -> insertBlock(1, 2)).isInstanceOf(DuplicateKeyException.class)
			.hasMessageContaining("user_blocks_pkey");
		assertThatThrownBy(() -> insertBlock(1, 1)).isInstanceOf(DataIntegrityViolationException.class)
			.hasMessageContaining("user_blocks_no_self_block");
	}

	@Test
	void deletesRelatedBlocksWithUser() {
		insertUser(1, null);
		insertUser(2, null);
		insertUser(3, null);
		insertBlock(1, 2);
		insertBlock(3, 1);
		insertBlock(2, 3);

		jdbc.update("DELETE FROM users WHERE roblox_user_id = 1");

		assertThat(jdbc.queryForList("SELECT blocker_id FROM user_blocks", Long.class)).containsExactly(2L);
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, ?, ?)", id, "user" + id,
				handle);
	}

	private void insertBlock(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

}
