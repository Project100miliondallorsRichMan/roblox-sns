package com.robloxsns;

import java.util.List;
import java.util.Set;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class PostService {

	private static final Set<String> BG_PRESETS = Set.of("CORAL", "AMBER", "MINT", "SKY", "LAVENDER", "CHARCOAL");

	private static final Set<String> LOCKED_BG_PRESETS = Set.of("SUNSET", "NIGHT");

	private final UserRepository users;

	private final PostRepository posts;

	private final TopicRepository topics;

	private final DecorationService decorations;

	PostService(UserRepository users, PostRepository posts, TopicRepository topics, DecorationService decorations) {
		this.users = users;
		this.posts = posts;
		this.topics = topics;
		this.decorations = decorations;
	}

	@Transactional
	Post create(long userId, PostRequest request) {
		validate(request);
		require(request.topicId() == null || topics.hasStarted(request.topicId()), HttpStatus.BAD_REQUEST,
				"INVALID_REQUEST");
		HandleState author = lockUser(userId);
		require(author.handle() != null, HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		require(!author.suspended(), HttpStatus.FORBIDDEN, "ACCOUNT_SUSPENDED");
		if (request.bgPreset() != null && LOCKED_BG_PRESETS.contains(request.bgPreset())) {
			DecorationPage unlocks = decorations.findDecorations(userId);
			require(unlocks.decorations().stream()
				.anyMatch(decoration -> decoration.name().equals(request.bgPreset())
						&& unlocks.points() >= decoration.requiredPoints()), HttpStatus.FORBIDDEN, "DECORATION_LOCKED");
		}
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

	PostPage findByAuthor(String handle, Long cursor, int limit) {
		validatePaging(cursor, limit);
		return toPage(posts.findByAuthor(handle, startBefore(cursor), limit + 1), limit);
	}

	PostPage findFeed(Long topicId, Long cursor, int limit) {
		validatePaging(cursor, limit);
		long beforeId = startBefore(cursor);
		return toPage(topicId == null ? posts.findAll(beforeId, limit + 1)
				: posts.findByTopic(topicId, beforeId, limit + 1), limit);
	}

	PostPage findByFollowing(long userId, Long cursor, int limit) {
		validatePaging(cursor, limit);
		return toPage(posts.findByFollowing(userId, startBefore(cursor), limit + 1), limit);
	}

	Long findLatestId() {
		return posts.findLatestId();
	}

	private void validatePaging(Long cursor, int limit) {
		require(limit >= 1 && limit <= 50 && (cursor == null || cursor > 0), HttpStatus.BAD_REQUEST,
				"INVALID_REQUEST");
	}

	private long startBefore(Long cursor) {
		return cursor == null ? Long.MAX_VALUE : cursor;
	}

	private PostPage toPage(List<Post> found, int limit) {
		if (found.size() <= limit) {
			return new PostPage(found, null);
		}
		return new PostPage(found.subList(0, limit), found.get(limit - 1).id());
	}

	private HandleState lockUser(long userId) {
		return users.lockHandleState(userId)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND"));
	}

	private void validate(PostRequest request) {
		boolean isOutfit = "OUTFIT".equals(request.type());
		boolean contentMatchesType = isOutfit
				? request.outfit() != null && request.outfit().isObject() && request.bgPreset() == null
						&& !request.outfit().toString().contains("\\u0000")
				: "TEXT_CARD".equals(request.type()) && (request.outfit() == null || request.outfit().isNull())
						&& request.bgPreset() != null
						&& (BG_PRESETS.contains(request.bgPreset()) || LOCKED_BG_PRESETS.contains(request.bgPreset()));
		require(contentMatchesType, HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		String caption = request.caption();
		boolean validCaption = caption == null ? isOutfit
				: !caption.isBlank() && caption.indexOf('\0') < 0 && caption.codePointCount(0, caption.length()) <= 150;
		require(validCaption, HttpStatus.BAD_REQUEST, "INVALID_TEXT");
	}

	private void require(boolean satisfied, HttpStatus status, String code) {
		if (!satisfied) {
			throw new ApiException(status, code);
		}
	}

}
