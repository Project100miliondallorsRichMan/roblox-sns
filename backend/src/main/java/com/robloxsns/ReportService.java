package com.robloxsns;

import java.util.Optional;
import java.util.Set;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class ReportService {

	private static final Set<String> TARGET_TYPES = Set.of("POST", "COMMENT", "USER");

	private static final Set<String> REASONS = Set.of("INAPPROPRIATE", "HARASSMENT", "SPAM", "PERSONAL_INFO", "OTHER");

	private static final int HIDE_THRESHOLD = 5;

	private final UserRepository users;

	private final CommentRepository comments;

	private final ReportRepository reports;

	ReportService(UserRepository users, CommentRepository comments, ReportRepository reports) {
		this.users = users;
		this.comments = comments;
		this.reports = reports;
	}

	@Transactional
	void create(long userId, ReportRequest request) {
		validate(userId, request);
		require(users.lockHandleState(userId).isPresent(), HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
		long ownerId = lockTargetOwner(userId, request.targetType(), request.targetId())
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND"));
		require(ownerId != userId, HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		require(reports.insert(userId, request), HttpStatus.CONFLICT, "ALREADY_REPORTED");
		hideIfReportedEnough(request.targetType(), request.targetId());
	}

	private void hideIfReportedEnough(String targetType, long targetId) {
		if (targetType.equals("USER") || reports.countOpen(targetType, targetId) < HIDE_THRESHOLD) {
			return;
		}
		if (targetType.equals("POST")) {
			reports.hidePost(targetId);
		}
		else {
			comments.refreshCount(reports.hideComment(targetId));
		}
	}

	private Optional<Long> lockTargetOwner(long userId, String targetType, long targetId) {
		return switch (targetType) {
			case "POST" -> reports.lockAuthorOfVisibleOrOwnPost(targetId, userId);
			case "COMMENT" -> {
				reports.lockPostOfComment(targetId);
				yield reports.lockAuthorOfVisibleOrOwnComment(targetId, userId);
			}
			default -> reports.findUserId(targetId);
		};
	}

	private void validate(long userId, ReportRequest request) {
		require(request.targetType() != null && TARGET_TYPES.contains(request.targetType())
				&& request.targetId() != null && request.reason() != null && REASONS.contains(request.reason())
				&& !(request.targetType().equals("USER") && request.targetId() == userId), HttpStatus.BAD_REQUEST,
				"INVALID_REQUEST");
	}

	private void require(boolean satisfied, HttpStatus status, String code) {
		if (!satisfied) {
			throw new ApiException(status, code);
		}
	}

}
