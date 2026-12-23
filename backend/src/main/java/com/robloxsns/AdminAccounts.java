package com.robloxsns;

import java.util.List;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.stereotype.Repository;

@Repository
class AdminAccounts {

	private final BCryptPasswordEncoder encoder = new BCryptPasswordEncoder();

	private final String unknownAccountHash = encoder.encode(UUID.randomUUID().toString());

	private final JdbcTemplate jdbc;

	AdminAccounts(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	void create(String loginId, String password) {
		jdbc.update("INSERT INTO admin_accounts (login_id, password_hash) VALUES (?, ?)", loginId,
				encoder.encode(password));
	}

	void verify(String loginId, String password) {
		List<String> hashes = countAttemptAndFindHash(loginId);
		if (hashes.isEmpty() && isLocked(loginId)) {
			throw new ApiException(HttpStatus.TOO_MANY_REQUESTS, "LOGIN_LOCKED");
		}
		boolean matches = encoder.matches(password, hashes.isEmpty() ? unknownAccountHash : hashes.getFirst());
		if (hashes.isEmpty() || !matches) {
			throw new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS");
		}
		jdbc.update("UPDATE admin_accounts SET failed_count = 0, locked_until = NULL WHERE login_id = ?", loginId);
	}

	private List<String> countAttemptAndFindHash(String loginId) {
		return jdbc.queryForList("""
				UPDATE admin_accounts SET
				    failed_count = CASE WHEN locked_until IS NULL THEN failed_count + 1 ELSE 1 END,
				    locked_until = CASE WHEN locked_until IS NULL AND failed_count >= 4
				        THEN now() + interval '15 minutes' END
				WHERE login_id = ? AND (locked_until IS NULL OR locked_until <= now())
				RETURNING password_hash
				""", String.class, loginId);
	}

	private boolean isLocked(String loginId) {
		return jdbc.queryForObject("SELECT EXISTS (SELECT FROM admin_accounts WHERE login_id = ? AND locked_until > now())",
				Boolean.class, loginId);
	}

}
