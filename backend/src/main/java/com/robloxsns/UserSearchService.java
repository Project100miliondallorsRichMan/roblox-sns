package com.robloxsns;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

@Service
class UserSearchService {

	private final UserSearchRepository users;

	private final FollowRepository follows;

	UserSearchService(UserSearchRepository users, FollowRepository follows) {
		this.users = users;
		this.follows = follows;
	}

	List<UserSearchItem> search(long viewerId, String query, int limit) {
		checkRequest(query.matches("^[a-z0-9_.]{1,20}$"), limit);
		return users.search(viewerId, query, limit);
	}

	UserSearchPage findFollowers(long viewerId, long userId, long cursor, int limit) {
		return findPage("follower_id", "following_id", viewerId, userId, cursor, limit);
	}

	UserSearchPage findFollowing(long viewerId, long userId, long cursor, int limit) {
		return findPage("following_id", "follower_id", viewerId, userId, cursor, limit);
	}

	private UserSearchPage findPage(String listed, String owner, long viewerId, long userId, long cursor, int limit) {
		checkRequest(cursor > 0, limit);
		if (!follows.existsWithoutBlock(viewerId, userId)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND");
		}
		List<UserSearchItem> found = users.findFollows(listed, owner, viewerId, userId, cursor, limit + 1);
		if (found.size() <= limit) {
			return new UserSearchPage(found, null);
		}
		return new UserSearchPage(found.subList(0, limit), found.get(limit - 1).userId());
	}

	private void checkRequest(boolean valid, int limit) {
		if (!valid || limit < 1 || limit > 50) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
	}

}
