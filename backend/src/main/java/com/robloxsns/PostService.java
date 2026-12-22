package com.robloxsns;

import java.util.Set;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class PostService {

	private static final Set<String> BG_PRESETS = Set.of("CORAL", "AMBER", "MINT", "SKY", "LAVENDER", "CHARCOAL");

	private final UserRepository users;

	private final PostRepository posts;

	PostService(UserRepository users, PostRepository posts) {
		this.users = users;
		this.posts = posts;
	}

	@Transactional
	Post create(long userId, PostRequest request) {
		validate(request);
		HandleState author = lockUser(userId);
		require(author.handle() != null, HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		require(!author.suspended(), HttpStatus.FORBIDDEN, "ACCOUNT_SUSPENDED");
		if (request.caption() != null) {
			require(!author.coolingDown(), HttpStatus.TOO_MANY_REQUESTS, "TEXT_COOLDOWN");
			users.startTextCooldown(userId);
		}
		return posts.insert(userId, author.handle(), request);
	}

	void delete(long userId, long postId) {
		lockUser(userId);
		require(posts.deleteByAuthor(postId, userId), HttpStatus.NOT_FOUND, "NOT_FOUND");
	}

	private HandleState lockUser(long userId) {
		return users.lockHandleState(userId)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND"));
	}

	private void validate(PostRequest request) {
		boolean isOutfit = "OUTFIT".equals(request.type());
		boolean hasOutfit = request.outfit() != null && !request.outfit().isNull();
		boolean contentMatchesType = isOutfit
				? hasOutfit && request.outfit().isObject() && request.bgPreset() == null
				: "TEXT_CARD".equals(request.type()) && !hasOutfit && request.bgPreset() != null
						&& BG_PRESETS.contains(request.bgPreset());
		require(contentMatchesType && request.topicId() == null, HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		String caption = request.caption();
		boolean validCaption = caption == null ? isOutfit
				: !caption.isBlank() && caption.codePointCount(0, caption.length()) <= 150;
		require(validCaption, HttpStatus.BAD_REQUEST, "INVALID_TEXT");
	}

	private void require(boolean satisfied, HttpStatus status, String code) {
		if (!satisfied) {
			throw new ApiException(status, code);
		}
	}

}
