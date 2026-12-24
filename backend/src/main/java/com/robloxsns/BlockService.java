package com.robloxsns;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class BlockService {

	private final BlockRepository blocks;

	private final UserRepository users;

	BlockService(BlockRepository blocks, UserRepository users) {
		this.blocks = blocks;
		this.users = users;
	}

	@Transactional
	List<Long> block(long userId, long targetId) {
		checkRequest(userId, targetId);
		if (!blocks.userExists(targetId)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND");
		}
		blocks.lockUsers(userId, targetId);
		blocks.insert(userId, targetId);
		blocks.deleteFollowsBetween(userId, targetId);
		return users.findHiddenUserIds(userId);
	}

	List<Long> unblock(long userId, long targetId) {
		checkRequest(userId, targetId);
		blocks.delete(userId, targetId);
		return users.findHiddenUserIds(userId);
	}

	UserSearchPage findBlocks(long userId, Long cursor, int limit) {
		if ((cursor != null && cursor < 1) || limit < 1 || limit > 50) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		if (!blocks.userExists(userId)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
		}
		List<UserSearchItem> found = blocks.findBlocked(userId, cursor == null ? Long.MAX_VALUE : cursor, limit + 1);
		if (found.size() <= limit) {
			return new UserSearchPage(found, null);
		}
		return new UserSearchPage(found.subList(0, limit), found.get(limit - 1).userId());
	}

	private void checkRequest(long userId, long targetId) {
		if (userId == targetId) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		if (!blocks.userExists(userId)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
		}
	}

}
