package com.robloxsns;

import java.security.SecureRandom;
import java.util.Base64;

import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.stereotype.Component;

@Component
class AdminAccountCreator implements ApplicationRunner {

	private final AdminAccounts accounts;

	AdminAccountCreator(AdminAccounts accounts) {
		this.accounts = accounts;
	}

	@Override
	public void run(ApplicationArguments args) {
		if (!args.containsOption("create-admin")) {
			return;
		}
		byte[] random = new byte[24];
		new SecureRandom().nextBytes(random);
		String password = Base64.getUrlEncoder().withoutPadding().encodeToString(random);
		accounts.create(String.join(",", args.getOptionValues("create-admin")), password);
		System.out.println(password);
		System.exit(0);
	}

}
