package com.robloxsns;

import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class UserRepository {

	private final JdbcTemplate jdbc;

	UserRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	String upsert(long userId, String username) {
		return jdbc.queryForObject("""
				INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, ?)
				ON CONFLICT (roblox_user_id) DO UPDATE SET roblox_username = EXCLUDED.roblox_username
				RETURNING handle
				""", String.class, userId, username);
	}

	List<Long> findHiddenUserIds(long userId) {
		return jdbc.queryForList("""
				SELECT blocked_id FROM user_blocks WHERE blocker_id = ?
				UNION
				SELECT blocker_id FROM user_blocks WHERE blocked_id = ?
				""", Long.class, userId, userId);
	}

	Optional<HandleState> lockHandleState(long userId) {
		return jdbc.query("""
				SELECT handle, bio, status = 'SUSPENDED' AS suspended,
				    handle_changed_at > now() - interval '30 days' AS change_limited,
				    last_text_submitted_at > now() - interval '60 seconds' AS cooling_down
				FROM users WHERE roblox_user_id = ? FOR UPDATE
				""", (rs, row) -> new HandleState(rs.getString("handle"), rs.getString("bio"),
				rs.getBoolean("suspended"), rs.getBoolean("change_limited"), rs.getBoolean("cooling_down")), userId)
			.stream()
			.findFirst();
	}

	void setFirstHandle(long userId, String handle) {
		jdbc.update("UPDATE users SET handle = ? WHERE roblox_user_id = ?", handle, userId);
	}

	void replaceHandle(long userId, String handle) {
		jdbc.update("""
				UPDATE users SET handle = ?, handle_changed_at = now(), last_text_submitted_at = now()
				WHERE roblox_user_id = ?
				""", handle, userId);
	}

	void saveBio(long userId, String bio) {
		jdbc.update("UPDATE users SET bio = ?, last_text_submitted_at = now() WHERE roblox_user_id = ?", bio, userId);
	}

	void startTextCooldown(long userId) {
		jdbc.update("UPDATE users SET last_text_submitted_at = now() WHERE roblox_user_id = ?", userId);
	}

}
