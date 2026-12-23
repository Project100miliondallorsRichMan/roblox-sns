package com.robloxsns;

import java.time.OffsetDateTime;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import tools.jackson.databind.JsonNode;

@Repository
class PostRepository {

	private final JdbcTemplate jdbc;

	PostRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	Post insert(long authorId, String authorHandle, PostRequest request) {
		JsonNode outfit = request.type().equals("OUTFIT") ? request.outfit() : null;
		return jdbc.queryForObject("""
				INSERT INTO posts (author_id, post_type, outfit_data, bg_preset, caption)
				VALUES (?, ?, CAST(? AS jsonb), ?, ?)
				RETURNING id, created_at
				""", (rs, row) -> new Post(rs.getLong("id"), authorId, authorHandle, request.type(), outfit,
				request.bgPreset(), request.caption(), null, 0, 0,
				rs.getObject("created_at", OffsetDateTime.class).toEpochSecond()), authorId, request.type(),
				outfit == null ? null : outfit.toString(), request.bgPreset(), request.caption());
	}

	boolean deleteByAuthor(long postId, long authorId) {
		return jdbc.update("DELETE FROM posts WHERE id = ? AND author_id = ?", postId, authorId) == 1;
	}

}
