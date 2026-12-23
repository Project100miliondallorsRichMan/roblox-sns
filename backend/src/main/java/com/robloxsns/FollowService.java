package com.robloxsns;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

@Service
class FollowService {

	private final FollowRepository follows;

	FollowService(FollowRepository follows) {
		this.follows = follows;
	}

	void follow(long followerId, long followingId) {
		checkRequest(followerId, followingId);
		if (!follows.existsWithoutBlock(followerId, followingId)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND");
		}
		follows.insert(followerId, followingId);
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
