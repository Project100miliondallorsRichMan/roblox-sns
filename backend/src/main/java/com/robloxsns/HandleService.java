package com.robloxsns;

import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class HandleService {

	private final UserRepository users;

	HandleService(UserRepository users) {
		this.users = users;
	}

	@Transactional
	void changeHandle(long userId, String handle) {
		if (handle == null || !handle.matches("^[a-z0-9_.]{3,20}$")) {
			throw new HandleException(HttpStatus.BAD_REQUEST, "INVALID_HANDLE");
		}
		HandleState current = users.lockHandleState(userId)
			.orElseThrow(() -> new HandleException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND"));
		if (handle.equals(current.handle())) {
			return;
		}
		try {
			if (current.handle() == null) {
				users.setFirstHandle(userId, handle);
				return;
			}
			if (current.changeLimited()) {
				throw new HandleException(HttpStatus.TOO_MANY_REQUESTS, "HANDLE_CHANGE_LIMIT");
			}
			if (current.coolingDown()) {
				throw new HandleException(HttpStatus.TOO_MANY_REQUESTS, "TEXT_COOLDOWN");
			}
			users.replaceHandle(userId, handle);
		}
		catch (DuplicateKeyException e) {
			throw new HandleException(HttpStatus.CONFLICT, "HANDLE_TAKEN");
		}
	}

}
