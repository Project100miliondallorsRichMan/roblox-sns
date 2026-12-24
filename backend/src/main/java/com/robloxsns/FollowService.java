package com.robloxsns;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class FollowService {

	private final FollowRepository follows;

	private final BlockRepository blocks;

	private final NotificationRepository notifications;

	FollowService(FollowRepository follows, BlockRepository blocks, NotificationRepository notifications) {
		this.follows = follows;
		this.blocks = blocks;
		this.notifications = notifications;
	}

	@Transactional
	void follow(long followerId, long followingId) {
		checkRequest(followerId, followingId);
		blocks.lockUsers(followerId, followingId);
		if (!follows.existsWithoutBlock(followerId, followingId)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND");
		}
		follows.insert(followerId, followingId);
		notifications.create(followingId, followerId, "FOLLOW", null);
	}

	void unfollow(long followerId, long followingId) {
		checkRequest(followerId, followingId);
		follows.delete(followerId, followingId);
	}

	private void checkRequest(long followerId, long followingId) {
		if (followerId == followingId) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		boolean suspended = follows.findSuspended(followerId)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND"));
		if (suspended) {
			throw new ApiException(HttpStatus.FORBIDDEN, "ACCOUNT_SUSPENDED");
		}
	}

}
