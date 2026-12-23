package com.robloxsns;

import java.util.List;

record PostPage(List<Post> posts, Long nextCursor) {
}
