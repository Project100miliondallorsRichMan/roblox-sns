package com.robloxsns;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

@Service
class DecorationService {

	private static final List<Decoration> DECORATIONS = List.of(new Decoration("BACKGROUND", "SUNSET", 50),
			new Decoration("BORDER", "SILVER", 100), new Decoration("BACKGROUND", "NIGHT", 200),
			new Decoration("BORDER", "GOLD", 300));

	private final DecorationRepository decorations;

	private final BlockRepository blocks;

	DecorationService(DecorationRepository decorations, BlockRepository blocks) {
		this.decorations = decorations;
		this.blocks = blocks;
	}

	DecorationPage findDecorations(long userId) {
		if (!blocks.userExists(userId)) {
			throw new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
		}
		return new DecorationPage(points(userId), DECORATIONS);
	}

	int points(long userId) {
		return decorations.points(userId);
	}

}
