package com.robloxsns;

import java.util.List;

record CommentPage(List<Comment> comments, Long nextCursor) {
}
