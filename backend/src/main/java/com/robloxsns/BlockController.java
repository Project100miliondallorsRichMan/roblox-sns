package com.robloxsns;

import java.util.List;
import java.util.Map;

import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
class BlockController {

	private final BlockService blocks;

	BlockController(BlockService blocks) {
		this.blocks = blocks;
	}

	@GetMapping("/api/users/me/blocks")
	UserSearchPage findBlocks(@RequestHeader("X-Roblox-User-Id") long userId,
			@RequestParam(required = false) Long cursor, @RequestParam(defaultValue = "20") int limit) {
		return blocks.findBlocks(userId, cursor, limit);
	}

	@PutMapping("/api/users/{id}/block")
	Map<String, List<Long>> block(@RequestHeader("X-Roblox-User-Id") long userId, @PathVariable long id) {
		return Map.of("hiddenUserIds", blocks.block(userId, id));
	}

	@DeleteMapping("/api/users/{id}/block")
	Map<String, List<Long>> unblock(@RequestHeader("X-Roblox-User-Id") long userId, @PathVariable long id) {
		return Map.of("hiddenUserIds", blocks.unblock(userId, id));
	}

}
