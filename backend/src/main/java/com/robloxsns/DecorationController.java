package com.robloxsns;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

@RestController
class DecorationController {

	private final DecorationService decorations;

	DecorationController(DecorationService decorations) {
		this.decorations = decorations;
	}

	@GetMapping("/api/users/me/decorations")
	DecorationPage findDecorations(@RequestHeader("X-Roblox-User-Id") long userId) {
		return decorations.findDecorations(userId);
	}

}
