package com.robloxsns;

import java.util.List;

record ProfileView(long userId, String handle, String bio, String border, long postCount, long followerCount,
		long followingCount, boolean isFollowing, List<Post> posts, Long nextCursor) {
}
