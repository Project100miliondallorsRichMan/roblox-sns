package com.robloxsns;

import java.util.Optional;

import org.springframework.jdbc.core.DataClassRowMapper;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

@Repository
class AdminUsers {

	private final RowMapper<AdminUserResponse> mapper = new DataClassRowMapper<>(AdminUserResponse.class);

	private final JdbcTemplate jdbc;

	AdminUsers(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	Optional<AdminUserResponse> findByHandleOrUsername(String name) {
		return jdbc.query("""
				SELECT roblox_user_id AS user_id, roblox_username AS username, handle, status
				FROM users WHERE handle = lower(?) OR lower(roblox_username) = lower(?)
				ORDER BY handle IS NOT DISTINCT FROM lower(?) DESC, created_at DESC LIMIT 1
				""", mapper, name, name, name).stream().findFirst();
	}

	Optional<AdminUserResponse> changeStatus(long userId, String status) {
		return jdbc.query("""
				UPDATE users SET status = ? WHERE roblox_user_id = ?
				RETURNING roblox_user_id AS user_id, roblox_username AS username, handle, status
				""", mapper, status, userId).stream().findFirst();
	}

}
