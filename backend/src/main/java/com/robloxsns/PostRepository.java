package com.robloxsns;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@Repository
class PostRepository {

	private final JdbcTemplate jdbc;

	private final JsonMapper json;

	PostRepository(JdbcTemplate jdbc, JsonMapper json) {
		this.jdbc = jdbc;
		this.json = json;
	}

	Post insert(long authorId, String authorHandle, PostRequest request) {
		JsonNode outfit = request.type().equals("OUTFIT") ? request.outfit() : null;
		return jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, outfit_data, bg_preset, caption, topic_id)
				VALUES (?, ?, CAST(? AS jsonb), ?, ?, ?)
				RETURNING id, created_at
				""", (rs, row) -> new Post(rs.getLong("id"), authorId, authorHandle, request.type(), outfit,
				request.bgPreset(), request.caption(), request.topicId(), 0, 0,
				rs.getObject("created_at", OffsetDateTime.class).toEpochSecond()), authorId, request.type(),
				outfit == null ? null : outfit.toString(), request.bgPreset(), request.caption(),
				request.topicId());
	}

	boolean deleteByAuthor(long postId, long authorId) {
		return jdbc.update("DELETE FROM posts WHERE id = ? AND author_id = ?", postId, authorId) == 1;
	}

	List<Post> findByAuthor(String handle, long beforeId, int count) {
		return jdbc.query("""
				SELECT p.*, u.handle FROM posts p JOIN users u ON u.roblox_user_id = p.author_id
				WHERE u.handle = ? AND p.id < ? AND NOT p.is_hidden
				ORDER BY p.id DESC LIMIT ?
				""", this::toPost, handle, beforeId, count);
	}

	List<Post> findAll(long beforeId, int count) {
		return jdbc.query("""
				SELECT p.*, u.handle FROM posts p JOIN users u ON u.roblox_user_id = p.author_id
				WHERE p.id < ? AND NOT p.is_hidden
				ORDER BY p.id DESC LIMIT ?
				""", this::toPost, beforeId, count);
	}

	List<Post> findByTopic(long topicId, long beforeId, int count) {
		return jdbc.query("""
				SELECT p.*, u.handle FROM posts p JOIN users u ON u.roblox_user_id = p.author_id
				WHERE p.topic_id = ? AND p.id < ? AND NOT p.is_hidden
				ORDER BY p.id DESC LIMIT ?
				""", this::toPost, topicId, beforeId, count);
	}

	List<Post> findByFollowing(long userId, long beforeId, int count) {
		return jdbc.query("""
				SELECT p.*, u.handle FROM posts p JOIN users u ON u.roblox_user_id = p.author_id
				JOIN follows f ON f.following_id = p.author_id
				WHERE f.follower_id = ? AND p.id < ? AND NOT p.is_hidden AND NOT EXISTS (
				    SELECT 1 FROM user_blocks b
				    WHERE (b.blocker_id = f.follower_id AND b.blocked_id = f.following_id)
				        OR (b.blocker_id = f.following_id AND b.blocked_id = f.follower_id))
				ORDER BY p.id DESC LIMIT ?
				""", this::toPost, userId, beforeId, count);
	}

	Long findLatestId() {
		return jdbc.queryForObject("SELECT max(id) FROM posts WHERE NOT is_hidden", Long.class);
	}

	private Post toPost(ResultSet rs, int row) throws SQLException {
		String outfit = rs.getString("outfit_data");
		return new Post(rs.getLong("id"), rs.getLong("author_id"), rs.getString("handle"), rs.getString("post_type"),
				outfit == null ? null : json.readTree(outfit), rs.getString("bg_preset"), rs.getString("caption"),
				rs.getObject("topic_id", Long.class), rs.getInt("like_count"), rs.getInt("comment_count"),
				rs.getObject("created_at", OffsetDateTime.class).toEpochSecond());
	}

}
