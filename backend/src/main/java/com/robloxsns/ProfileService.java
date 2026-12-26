package com.robloxsns;

import java.util.Set;

import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class ProfileService {

	private static final Set<String> BORDERS = Set.of("SILVER", "GOLD");

	private final UserRepository users;

	private final PostService posts;

	private final DecorationService decorations;

	ProfileService(UserRepository users, PostService posts, DecorationService decorations) {
		this.users = users;
		this.posts = posts;
		this.decorations = decorations;
	}

	ProfileView findProfile(long viewerId, String handle, Long cursor, int limit) {
		PostPage page = posts.findByAuthor(handle, cursor, limit);
		return users.findProfile(handle, viewerId, page)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND"));
	}

	@Transactional
	ProfileResponse changeHandle(long userId, String handle) {
		if (handle == null || !handle.matches("^[a-z0-9_.]{3,20}$")) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_HANDLE");
		}
		HandleState current = lockActiveUser(userId);
		ProfileResponse changed = new ProfileResponse(handle, current.bio(), current.border());
		if (handle.equals(current.handle())) {
			return changed;
		}
		try {
			if (current.handle() == null) {
				users.setFirstHandle(userId, handle);
				return changed;
			}
			if (current.changeLimited()) {
				throw new ApiException(HttpStatus.TOO_MANY_REQUESTS, "HANDLE_CHANGE_LIMIT");
			}
			if (current.coolingDown()) {
				throw new ApiException(HttpStatus.TOO_MANY_REQUESTS, "TEXT_COOLDOWN");
			}
			users.replaceHandle(userId, handle);
			return changed;
		}
		catch (DuplicateKeyException e) {
			throw new ApiException(HttpStatus.CONFLICT, "HANDLE_TAKEN");
		}
	}

	@Transactional
	ProfileResponse changeBio(long userId, String bio) {
		if (!bio.matches(".{0,80}") || bio.indexOf('\0') >= 0) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_TEXT");
		}
		HandleState current = lockActiveUser(userId);
		if (current.coolingDown()) {
			throw new ApiException(HttpStatus.TOO_MANY_REQUESTS, "TEXT_COOLDOWN");
		}
		String saved = bio.isEmpty() ? null : bio;
		users.saveBio(userId, saved);
		return new ProfileResponse(current.handle(), saved, current.border());
	}

	@Transactional
	ProfileResponse changeBorder(long userId, String border) {
		if (!border.isEmpty() && !BORDERS.contains(border)) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		HandleState current = lockActiveUser(userId);
		String saved = border.isEmpty() ? null : border;
		if (saved != null) {
			DecorationPage unlocks = decorations.findDecorations(userId);
			if (unlocks.decorations().stream()
				.noneMatch(decoration -> decoration.name().equals(saved)
						&& unlocks.points() >= decoration.requiredPoints())) {
				throw new ApiException(HttpStatus.FORBIDDEN, "DECORATION_LOCKED");
			}
		}
		users.saveBorder(userId, saved);
		return new ProfileResponse(current.handle(), current.bio(), saved);
	}

	private HandleState lockActiveUser(long userId) {
		HandleState user = users.lockHandleState(userId)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND"));
		if (user.suspended()) {
			throw new ApiException(HttpStatus.FORBIDDEN, "ACCOUNT_SUSPENDED");
		}
		return user;
	}

}
