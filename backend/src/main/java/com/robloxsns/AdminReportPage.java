package com.robloxsns;

import java.util.List;

record AdminReportPage(List<AdminReport> reports, Long nextCursor) {
}
