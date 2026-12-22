package com.robloxsns;

import java.util.List;

record SyncResponse(String handle, List<Long> hiddenUserIds) {
}
