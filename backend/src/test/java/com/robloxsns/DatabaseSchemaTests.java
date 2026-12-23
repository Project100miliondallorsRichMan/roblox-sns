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

	@Test
	void savesValidOutfitAndTextCard() {
		insertUser(1, null);
		insertPost(1, "OUTFIT", "{}", null, null);
		insertPost(1, "OUTFIT", "{}", null, "코디 설명");
		insertPost(1, "TEXT_CARD", null, "MINT", "오늘은 초록");

		assertThat(jdbc.queryForList("SELECT post_type FROM posts ORDER BY id", String.class))
			.containsExactly("OUTFIT", "OUTFIT", "TEXT_CARD");
	}

	@Test
	void rejectsPostWithoutRequiredContent() {
		insertUser(1, null);

		assertThatThrownBy(() -> insertPost(1, "OUTFIT", null, null, "설명"))
			.isInstanceOf(DataIntegrityViolationException.class)
			.hasMessageContaining("posts_content_matches_type");
		assertThatThrownBy(() -> insertPost(1, "TEXT_CARD", null, null, "설명"))
			.isInstanceOf(DataIntegrityViolationException.class)
			.hasMessageContaining("posts_content_matches_type");
	}

	@Test
	void rejectsUnknownBgPreset() {
		insertUser(1, null);

		assertThatThrownBy(() -> insertPost(1, "TEXT_CARD", null, "PINK", "설명"))
			.isInstanceOf(DataIntegrityViolationException.class)
			.hasMessageContaining("posts_bg_preset_check");
	}

	@Test
	void rejectsPostWithMissingTopic() {
		insertUser(1, null);

		assertThatThrownBy(() -> jdbc.update(
				"INSERT INTO posts (author_id, post_type, outfit_data, topic_id) VALUES (1, 'OUTFIT', '{}', 0)"))
			.isInstanceOf(DataIntegrityViolationException.class)
			.hasMessageContaining("posts_topic_id_fkey");
	}

	@Test
	void rejectsDuplicateFollowAndSelfFollow() {
		insertUser(1, null);
		insertUser(2, null);
		insertFollow(1, 2);

		assertThatThrownBy(() -> insertFollow(1, 2)).isInstanceOf(DuplicateKeyException.class)
			.hasMessageContaining("follows_pkey");
		assertThatThrownBy(() -> insertFollow(1, 1)).isInstanceOf(DataIntegrityViolationException.class)
			.hasMessageContaining("follows_no_self_follow");
	}

	@Test
	void deletesPostsAndFollowsWithUser() {
		insertUser(1, null);
		insertUser(2, null);
		insertUser(3, null);
		insertPost(1, "OUTFIT", "{}", null, null);
		insertPost(2, "OUTFIT", "{}", null, null);
		insertFollow(1, 2);
		insertFollow(3, 1);
		insertFollow(2, 3);

		jdbc.update("DELETE FROM users WHERE roblox_user_id = 1");

		assertThat(jdbc.queryForList("SELECT author_id FROM posts", Long.class)).containsExactly(2L);
		assertThat(jdbc.queryForList("SELECT follower_id FROM follows", Long.class)).containsExactly(2L);
	}

	private void insertUser(long id, String handle) {
		jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, ?, ?)", id, "user" + id,
				handle);
	}

	private void insertBlock(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", blockerId, blockedId);
	}

	private void insertPost(long authorId, String type, String outfit, String bgPreset, String caption) {
		jdbc.update("INSERT INTO posts (author_id, post_type, outfit_data, bg_preset, caption) "
				+ "VALUES (?, ?, CAST(? AS jsonb), ?, ?)", authorId, type, outfit, bgPreset, caption);
	}

	private void insertFollow(long followerId, long followingId) {
		jdbc.update("INSERT INTO follows (follower_id, following_id) VALUES (?, ?)", followerId, followingId);
	}

}
