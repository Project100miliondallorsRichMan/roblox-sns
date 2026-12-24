package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Duration;
import java.time.Instant;

import org.junit.jupiter.api.Test;

class LoginAttemptsTests {

	private static final String IP = "203.0.113.1";

	private Instant now = Instant.parse("2026-12-24T00:00:00Z");

	private final LoginAttempts attempts = new LoginAttempts(() -> now);

	@Test
	void unlocksFifteenMinutesAfterFifthAttempt() {
		addTimes(4);
		pass(Duration.ofMinutes(10));
		addTimes(1);
		expectLocked();

		pass(Duration.ofMinutes(15).minusMillis(1));
		expectLocked();
		pass(Duration.ofMillis(1));
		addTimes(5);
		expectLocked();
	}

	@Test
	void countsOnlyAttemptsOfLastFifteenMinutes() {
		for (int i = 0; i < 10; i++) {
			addTimes(1);
			pass(Duration.ofMinutes(4));
		}
	}

	@Test
	void locksForFiveAttemptsWithinAnyFifteenMinutes() {
		addTimes(1);
		pass(Duration.ofMinutes(14));
		addTimes(3);
		pass(Duration.ofMinutes(2));
		addTimes(2);
		expectLocked();
	}

	@Test
	void forgetsOldestIpOverLimit() {
		addTimes(5);
		for (int i = 1; i < LoginAttempts.MAX_IPS; i++) {
			attempts.add("ip-" + i);
		}
		expectLocked();

		attempts.add("one-more");
		addTimes(1);
	}

	private void addTimes(int count) {
		for (int i = 0; i < count; i++) {
			attempts.add(IP);
		}
	}

	private void pass(Duration duration) {
		now = now.plus(duration);
	}

	private void expectLocked() {
		assertThatThrownBy(() -> attempts.add(IP)).isInstanceOf(ApiException.class).hasMessage("LOGIN_LOCKED");
	}

}
