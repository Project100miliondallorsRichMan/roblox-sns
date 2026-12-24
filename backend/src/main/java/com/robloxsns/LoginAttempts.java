package com.robloxsns;

import java.time.Duration;
import java.time.Instant;
import java.time.InstantSource;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;

@Component
class LoginAttempts {

	static final int MAX_IPS = 10_000;

	private static final int MAX_ATTEMPTS = 5;

	private static final Duration LOCK_TIME = Duration.ofMinutes(15);

	private final LinkedHashMap<String, List<Instant>> attemptsByIp = new LinkedHashMap<>();

	private final InstantSource clock;

	LoginAttempts() {
		this(InstantSource.system());
	}

	LoginAttempts(InstantSource clock) {
		this.clock = clock;
	}

	synchronized void add(String ip) {
		Instant now = clock.instant();
		Instant expired = now.minus(LOCK_TIME);
		attemptsByIp.values().removeIf(attempts -> !attempts.getLast().isAfter(expired));
		List<Instant> attempts = new ArrayList<>(attemptsByIp.getOrDefault(ip, List.of()));
		if (attempts.size() == MAX_ATTEMPTS) {
			throw new ApiException(HttpStatus.TOO_MANY_REQUESTS, "LOGIN_LOCKED");
		}
		attempts.removeIf(attempt -> !attempt.isAfter(expired));
		attempts.add(now);
		attemptsByIp.putLast(ip, attempts);
		if (attemptsByIp.size() > MAX_IPS) {
			attemptsByIp.pollFirstEntry();
		}
	}

	synchronized void clear(String ip) {
		attemptsByIp.remove(ip);
	}

}
