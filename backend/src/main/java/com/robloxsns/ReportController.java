package com.robloxsns;

import java.util.Map;

import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

@RestController
class ReportController {

	private final ReportService reports;

	ReportController(ReportService reports) {
		this.reports = reports;
	}

	@PostMapping("/api/reports")
	Map<String, Object> create(@RequestHeader("X-Roblox-User-Id") long userId, @RequestBody ReportRequest request) {
		reports.create(userId, request);
		return Map.of();
	}

}
