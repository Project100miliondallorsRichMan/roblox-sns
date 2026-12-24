package com.robloxsns;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class CommentService {

	private final UserRepository users;

	private final CommentRepository comments;

	private final NotificationRepository notifications;

	CommentService(UserRepository users, CommentRepository comments, NotificationRepository notifications) {
		this.users = users;
		this.comments = comments;
		this.notifications = notifications;
	}

	@Transactional
	Comment create(long userId, long postId, CommentRequest request) {
		String content = request.content();
		require(content != null && !content.isBlank() && content.indexOf('\0') < 0
				&& content.codePointCount(0, content.length()) <= 100, HttpStatus.BAD_REQUEST, "INVALID_TEXT");
		HandleState author = lockUser(userId);
		require(author.handle() != null, HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		require(!author.suspended(), HttpStatus.FORBIDDEN, "ACCOUNT_SUSPENDED");
		long postAuthorId = comments.lockVisiblePostAuthor(postId).orElseThrow(this::notFound);
		require(!users.findHiddenUserIds(userId).contains(postAuthorId), HttpStatus.NOT_FOUND, "NOT_FOUND");
		require(!author.coolingDown(), HttpStatus.TOO_MANY_REQUESTS, "TEXT_COOLDOWN");
		Comment comment = comments.insert(postId, userId, author.handle(), content);
		comments.refreshCount(postId);
		users.startTextCooldown(userId);
		notifications.create(postAuthorId, userId, "COMMENT", postId);
		return comment;
	}

	@Transactional
	void delete(long userId, long commentId) {
		lockUser(userId);
		long postId = comments.lockPostOfDeletableComment(commentId, userId).orElseThrow(this::notFound);
		require(comments.delete(commentId), HttpStatus.NOT_FOUND, "NOT_FOUND");
		comments.refreshCount(postId);
	}

	@Transactional
	void unhideAsAdmin(long commentId) {
		long postId = comments.lockPostOfComment(commentId).orElseThrow(this::notFound);
		require(comments.unhide(commentId), HttpStatus.NOT_FOUND, "NOT_FOUND");
		comments.refreshCount(postId);
	}

	@Transactional
	void deleteAsAdmin(long commentId) {
		long postId = comments.lockPostOfComment(commentId).orElseThrow(this::notFound);
		require(comments.delete(commentId), HttpStatus.NOT_FOUND, "NOT_FOUND");
		comments.refreshCount(postId);
	}

	CommentPage findByPost(long postId, Long cursor, int limit) {
		require(limit >= 1 && limit <= 50 && (cursor == null || cursor > 0), HttpStatus.BAD_REQUEST,
				"INVALID_REQUEST");
		require(comments.existsVisiblePost(postId), HttpStatus.NOT_FOUND, "NOT_FOUND");
		List<Comment> found = comments.findByPost(postId, cursor == null ? Long.MAX_VALUE : cursor, limit + 1);
		if (found.size() <= limit) {
			return new CommentPage(found, null);
		}
		return new CommentPage(found.subList(0, limit), found.get(limit - 1).id());
	}

	private HandleState lockUser(long userId) {
		return users.lockHandleState(userId)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND"));
	}

	private ApiException notFound() {
		return new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND");
	}

	private void require(boolean satisfied, HttpStatus status, String code) {
		if (!satisfied) {
			throw new ApiException(status, code);
		}
	}

}
