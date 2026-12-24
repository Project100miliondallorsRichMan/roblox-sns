package com.robloxsns;

import java.util.List;

record NotificationPage(List<Notification> notifications, Long nextCursor) {
}
