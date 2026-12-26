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

	Optional<ProfileView> findProfile(String handle, long viewerId, PostPage page) {
		return jdbc.query("""
				SELECT roblox_user_id, bio, border,
				    (SELECT count(*) FROM posts WHERE author_id = roblox_user_id AND NOT is_hidden) AS post_count,
				    (SELECT count(*) FROM follows WHERE following_id = roblox_user_id) AS follower_count,
				    (SELECT count(*) FROM follows WHERE follower_id = roblox_user_id) AS following_count,
				    EXISTS (SELECT 1 FROM follows WHERE follower_id = ? AND following_id = roblox_user_id) AS is_following
				FROM users WHERE handle = ?
				""", (rs, row) -> new ProfileView(rs.getLong("roblox_user_id"), handle, rs.getString("bio"),
				rs.getString("border"), rs.getLong("post_count"), rs.getLong("follower_count"),
				rs.getLong("following_count"), rs.getBoolean("is_following"), page.posts(), page.nextCursor()),
				viewerId, handle)
			.stream()
			.findFirst();
	}

	Optional<HandleState> lockHandleState(long userId) {
		return jdbc.query("""
				SELECT handle, bio, border, status = 'SUSPENDED' AS suspended,
				    handle_changed_at > now() - interval '30 days' AS change_limited,
				    last_text_submitted_at > now() - interval '60 seconds' AS cooling_down
				FROM users WHERE roblox_user_id = ? FOR NO KEY UPDATE
				""", (rs, row) -> new HandleState(rs.getString("handle"), rs.getString("bio"),
				rs.getString("border"), rs.getBoolean("suspended"), rs.getBoolean("change_limited"),
				rs.getBoolean("cooling_down")), userId)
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

	void saveBorder(long userId, String border) {
		jdbc.update("UPDATE users SET border = ? WHERE roblox_user_id = ?", border, userId);
	}

	void startTextCooldown(long userId) {
		jdbc.update("UPDATE users SET last_text_submitted_at = now() WHERE roblox_user_id = ?", userId);
	}

}
