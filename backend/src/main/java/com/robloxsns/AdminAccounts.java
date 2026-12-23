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
		List<String> hashes = jdbc.queryForList("SELECT password_hash FROM admin_accounts WHERE login_id = ?",
				String.class, loginId);
		boolean matches = encoder.matches(password, hashes.isEmpty() ? unknownAccountHash : hashes.getFirst());
		if (hashes.isEmpty() || !matches) {
			throw new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS");
		}
	}

}
