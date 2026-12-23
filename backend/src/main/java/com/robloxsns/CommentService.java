package com.robloxsns;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class CommentService {

	private final UserRepository users;

	private final CommentRepository comments;

	CommentService(UserRepository users, CommentRepository comments) {
		this.users = users;
		this.comments = comments;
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
		return comment;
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
