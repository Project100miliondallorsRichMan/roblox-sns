package com.robloxsns;

import java.util.Map;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpSession;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class AdminController {

	private final AdminAccounts accounts;

	private final LoginAttempts attempts;

	AdminController(AdminAccounts accounts, LoginAttempts attempts) {
		this.accounts = accounts;
		this.attempts = attempts;
	}

	@PostMapping("/admin/login")
	Map<String, String> login(@RequestBody AdminLoginRequest login, HttpServletRequest request) {
		if (login.loginId() == null || login.loginId().indexOf('\0') >= 0 || login.password() == null) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		attempts.add(request.getRemoteAddr());
		accounts.verify(login.loginId(), login.password());
		attempts.clear(request.getRemoteAddr());
		HttpSession session = request.getSession();
		request.changeSessionId();
		session.setAttribute(AdminSessionFilter.LOGIN_ID, login.loginId());
		return Map.of();
	}

	@PostMapping("/admin/logout")
	Map<String, String> logout(HttpSession session) {
		session.invalidate();
		return Map.of();
	}

}
