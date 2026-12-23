package com.robloxsns;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
class TopicController {

	private final TopicRepository topics;

	TopicController(TopicRepository topics) {
		this.topics = topics;
	}

	@GetMapping("/api/topics/today")
	TopicResponse today() {
		return new TopicResponse(topics.findToday().orElse(null));
	}

}
