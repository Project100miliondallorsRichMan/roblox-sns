package com.robloxsns;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.SessionAttribute;

@RestController
class AdminReportController {

	private static final Set<String> STATUSES = Set.of("OPEN", "ACCEPTED", "DISMISSED");

	private final JdbcTemplate jdbc;

	private final CommentRepository comments;

	AdminReportController(JdbcTemplate jdbc, CommentRepository comments) {
		this.jdbc = jdbc;
		this.comments = comments;
	}

	@GetMapping("/admin/reports")
	AdminReportPage find(@RequestParam(defaultValue = "OPEN") String status,
			@RequestParam(required = false) Long cursor, @RequestParam(defaultValue = "20") int limit) {
		requireValid(STATUSES.contains(status) && limit >= 1 && limit <= 50 && (cursor == null || cursor > 0));
		List<AdminReport> found = findBefore(cursor == null ? Long.MAX_VALUE : cursor, status, limit + 1);
		if (found.size() <= limit) {
			return new AdminReportPage(found, null);
		}
		return new AdminReportPage(found.subList(0, limit), found.get(limit - 1).id());
	}

	@Transactional
	@PatchMapping("/admin/reports/{id}")
	Map<String, String> resolve(@SessionAttribute(AdminSessionFilter.LOGIN_ID) String loginId, @PathVariable long id,
			@RequestBody AdminReportRequest request) {
		String status = request.status();
		requireValid("ACCEPTED".equals(status) || "DISMISSED".equals(status));
		Optional<Long> postToUnhide = "DISMISSED".equals(status) ? lockPostOfTarget(id) : Optional.empty();
		int resolvedReports = resolveOpenReportsOfSameTarget(id, status, loginId);
		if (resolvedReports == 0 && !exists(id)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND");
		}
		if (resolvedReports > 0) {
			postToUnhide.ifPresent(postId -> unhideTarget(id, postId));
		}
		return Map.of();
	}

	private List<AdminReport> findBefore(long beforeId, String status, int count) {
		return jdbc.query("""
				SELECT r.*, COALESCE(p.caption, c.content, u.handle) AS target_text,
				    COALESCE(p.is_hidden, c.is_hidden, false) AS target_hidden,
				    COALESCE(p.id, c.id, u.roblox_user_id) IS NULL AS target_deleted
				FROM reports r
				LEFT JOIN posts p ON r.target_type = 'POST' AND p.id = r.target_id
				LEFT JOIN comments c ON r.target_type = 'COMMENT' AND c.id = r.target_id
				LEFT JOIN users u ON r.target_type = 'USER' AND u.roblox_user_id = r.target_id
				WHERE r.status = ? AND r.id < ?
				ORDER BY r.id DESC LIMIT ?
				""",
				(rs, row) -> new AdminReport(rs.getLong("id"), rs.getLong("reporter_id"), rs.getString("target_type"),
						rs.getLong("target_id"), rs.getString("reason"), rs.getString("status"),
						rs.getObject("created_at", OffsetDateTime.class).toEpochSecond(), rs.getString("target_text"),
						rs.getBoolean("target_hidden"), rs.getBoolean("target_deleted")),
				status, beforeId, count);
	}

	private Optional<Long> lockPostOfTarget(long reportId) {
		return jdbc.queryForList("""
				SELECT id FROM posts WHERE id = (
				    SELECT CASE r.target_type WHEN 'POST' THEN r.target_id WHEN 'COMMENT' THEN c.post_id END
				    FROM reports r LEFT JOIN comments c ON c.id = r.target_id
				    WHERE r.id = ?)
				FOR NO KEY UPDATE
				""", Long.class, reportId).stream().findFirst();
	}

	private void unhideTarget(long reportId, long postId) {
		Map<String, Object> target = jdbc.queryForMap("SELECT target_type, target_id FROM reports WHERE id = ?",
				reportId);
		if ("POST".equals(target.get("target_type"))) {
			jdbc.update("UPDATE posts SET is_hidden = false WHERE id = ?", postId);
		}
		else if (comments.unhide((Long) target.get("target_id"))) {
			comments.refreshCount(postId);
		}
	}

	private int resolveOpenReportsOfSameTarget(long id, String status, String loginId) {
		return jdbc.update("""
				UPDATE reports r SET status = ?, resolved_at = now(),
				    resolved_by = (SELECT a.id FROM admin_accounts a WHERE a.login_id = ?)
				FROM reports chosen
				WHERE chosen.id = ? AND chosen.status = 'OPEN' AND r.status = 'OPEN'
				    AND r.target_type = chosen.target_type AND r.target_id = chosen.target_id
				""", status, loginId, id);
	}

	private boolean exists(long id) {
		return jdbc.queryForObject("SELECT EXISTS (SELECT FROM reports WHERE id = ?)", Boolean.class, id);
	}

	private void requireValid(boolean valid) {
		if (!valid) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
	}

}
