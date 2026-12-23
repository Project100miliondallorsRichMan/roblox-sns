package com.robloxsns;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class AdminUserController {

	private final AdminUsers users;

	AdminUserController(AdminUsers users) {
		this.users = users;
	}

	@GetMapping("/admin/users/{handle}")
	AdminUserResponse find(@PathVariable String handle) {
		return users.findByHandleOrUsername(handle)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND"));
	}

	@PatchMapping("/admin/users/{id}")
	AdminUserResponse changeStatus(@PathVariable long id, @RequestBody AdminUserRequest request) {
		String status = request.status();
		if (!"ACTIVE".equals(status) && !"SUSPENDED".equals(status)) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		return users.changeStatus(id, status)
			.orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND"));
	}

}
