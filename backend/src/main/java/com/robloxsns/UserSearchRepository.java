package com.robloxsns;

import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

@Repository
class UserSearchRepository {

	private static final String NOT_BLOCKED = """
			 AND NOT EXISTS (
			    SELECT 1 FROM user_blocks
			    WHERE (blocker_id = ? AND blocked_id = roblox_user_id)
			        OR (blocker_id = roblox_user_id AND blocked_id = ?)
			)
			""";

	private static final RowMapper<UserSearchItem> ITEM = (rs, row) -> new UserSearchItem(
			rs.getLong("roblox_user_id"), rs.getString("handle"));

	private final JdbcTemplate jdbc;

	UserSearchRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	List<UserSearchItem> search(long viewerId, String query, int limit) {
		return jdbc.query("SELECT roblox_user_id, handle FROM users WHERE handle LIKE ?" + NOT_BLOCKED + """
				ORDER BY handle = ? DESC, starts_with(handle, ?) DESC, similarity(handle, ?) DESC, handle
				LIMIT ?
				""", ITEM, "%" + query.replace("_", "\\_") + "%", viewerId, viewerId, query, query, query, limit);
	}

	List<UserSearchItem> findFollows(String listed, String owner, long viewerId, long userId, long cursor, int limit) {
		return jdbc.query("""
				SELECT roblox_user_id, handle FROM follows JOIN users ON roblox_user_id = %s
				WHERE %s = ? AND roblox_user_id < ? AND handle IS NOT NULL
				""".formatted(listed, owner) + NOT_BLOCKED + "ORDER BY roblox_user_id DESC LIMIT ?", ITEM,
				userId, cursor, viewerId, viewerId, limit);
	}

}
