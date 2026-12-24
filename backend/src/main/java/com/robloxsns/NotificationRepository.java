package com.robloxsns;

import java.time.OffsetDateTime;
import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class NotificationRepository {

	private static final String VISIBLE = """
			FROM notifications n
			JOIN users u ON u.roblox_user_id = n.actor_id
			LEFT JOIN posts p ON p.id = n.post_id
			WHERE u.handle IS NOT NULL AND p.is_hidden IS NOT TRUE
			    AND NOT EXISTS (
			        SELECT 1 FROM user_blocks b
			        WHERE (b.blocker_id = n.recipient_id AND b.blocked_id = n.actor_id)
			            OR (b.blocker_id = n.actor_id AND b.blocked_id = n.recipient_id))
			""";

	private final JdbcTemplate jdbc;

	NotificationRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	void create(long recipientId, long actorId, String type, Long postId) {
		if (recipientId != actorId) {
			jdbc.update("""
					INSERT INTO notifications (recipient_id, actor_id, type, post_id) VALUES (?, ?, ?, ?)
					ON CONFLICT DO NOTHING
					""", recipientId, actorId, type, postId);
		}
	}

	List<Notification> find(long userId, long beforeId, int count) {
		return jdbc.query("SELECT n.*, u.handle, p.caption " + VISIBLE + """
				    AND n.recipient_id = ? AND n.id < ?
				ORDER BY n.id DESC LIMIT ?
				""", (rs, row) -> new Notification(rs.getLong("id"), rs.getString("type"), rs.getLong("actor_id"),
				rs.getString("handle"), rs.getObject("post_id", Long.class), rs.getString("caption"),
				rs.getObject("read_at") != null, rs.getObject("created_at", OffsetDateTime.class).toEpochSecond()),
				userId, beforeId, count);
	}

	List<Long> findUnread(List<Long> userIds) {
		return jdbc.queryForList("SELECT DISTINCT n.recipient_id " + VISIBLE + """
				    AND n.recipient_id = ANY (?) AND n.read_at IS NULL
				""", Long.class, userIds.stream().mapToLong(Long::longValue).toArray());
	}

	void markRead(long userId, long lastId) {
		jdbc.update("UPDATE notifications SET read_at = now() WHERE recipient_id = ? AND id <= ? AND read_at IS NULL",
				userId, lastId);
	}

}
