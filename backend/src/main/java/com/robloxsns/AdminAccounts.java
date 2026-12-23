package com.robloxsns;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.stereotype.Repository;

@Repository
class AdminAccounts {

	private final BCryptPasswordEncoder encoder = new BCryptPasswordEncoder();

	private final JdbcTemplate jdbc;

	AdminAccounts(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	void create(String loginId, String password) {
		jdbc.update("INSERT INTO admin_accounts (login_id, password_hash) VALUES (?, ?)", loginId,
				encoder.encode(password));
	}

}
