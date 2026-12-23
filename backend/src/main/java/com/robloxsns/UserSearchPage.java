package com.robloxsns;

import java.util.List;

record UserSearchPage(List<UserSearchItem> users, Long nextCursor) {
}
