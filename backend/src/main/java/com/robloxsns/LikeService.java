package com.robloxsns;

import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class LikeService {

	private final JdbcTemplate jdbc;

	LikeService(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	@Transactional
	void apply(List<LikeChange> likes) {
		validate(likes);
		Map<LikeKey, LikeChange> lastChanges = new LinkedHashMap<>();
		likes.forEach(like -> lastChanges.put(new LikeKey(like.userId(), like.postId()), like));
		long[] userIds = lastChanges.keySet().stream().mapToLong(LikeKey::userId).toArray();
		long[] postIds = lastChanges.keySet().stream().mapToLong(LikeKey::postId).toArray();
		lock(userIds, postIds);
		save(userIds, postIds, lastChanges.values());
		jdbc.update("""
				UPDATE posts SET like_count = (SELECT count(*) FROM post_likes WHERE post_id = posts.id)
				WHERE id = ANY (?)
				""", postIds);
	}

	List<LikeKey> findLiked(List<LikeKey> items) {
		validate(items);
		return jdbc.query("""
				SELECT user_id, post_id FROM post_likes
				WHERE (user_id, post_id) IN (SELECT * FROM unnest(?::bigint[], ?::bigint[]))
				""", (rs, row) -> new LikeKey(rs.getLong("user_id"), rs.getLong("post_id")),
				items.stream().mapToLong(LikeKey::userId).toArray(), items.stream().mapToLong(LikeKey::postId).toArray());
	}

	private void lock(long[] userIds, long[] postIds) {
		jdbc.queryForList("""
				SELECT roblox_user_id FROM users WHERE roblox_user_id = ANY (?)
				ORDER BY roblox_user_id FOR KEY SHARE
				""", Long.class, userIds);
		jdbc.queryForList("SELECT id FROM posts WHERE id = ANY (?) ORDER BY id FOR NO KEY UPDATE", Long.class, postIds);
	}

	private void save(long[] userIds, long[] postIds, Collection<LikeChange> likes) {
		jdbc.update("""
				WITH allowed AS (
				    SELECT l.user_id, l.post_id, l.liked
				    FROM unnest(?::bigint[], ?::bigint[], ?::boolean[]) AS l (user_id, post_id, liked)
				    JOIN users u ON u.roblox_user_id = l.user_id AND u.status = 'ACTIVE'
				    JOIN posts p ON p.id = l.post_id
				    WHERE NOT EXISTS (
				        SELECT 1 FROM user_blocks b
				        WHERE (b.blocker_id = l.user_id AND b.blocked_id = p.author_id)
				            OR (b.blocker_id = p.author_id AND b.blocked_id = l.user_id))
				), removed AS (
				    DELETE FROM post_likes pl USING allowed a
				    WHERE pl.post_id = a.post_id AND pl.user_id = a.user_id AND NOT a.liked
				), added AS (
				    INSERT INTO post_likes (post_id, user_id)
				    SELECT post_id, user_id FROM allowed WHERE liked
				    ON CONFLICT DO NOTHING
				    RETURNING post_id, user_id
				)
				INSERT INTO notifications (recipient_id, actor_id, type, post_id)
				SELECT p.author_id, added.user_id, 'LIKE', p.id
				FROM added JOIN posts p ON p.id = added.post_id
				WHERE p.author_id <> added.user_id
				ON CONFLICT DO NOTHING
				""", userIds, postIds, likes.stream().map(LikeChange::liked).toArray(Boolean[]::new));
	}

	private void validate(List<?> items) {
		if (items == null || items.size() > 1000 || items.stream().anyMatch(Objects::isNull)) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
	}

}
