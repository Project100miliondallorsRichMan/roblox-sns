package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpRequest.BodyPublishers;
import java.net.http.HttpResponse;
import java.net.http.HttpResponse.BodyHandlers;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.SpringBootTest.WebEnvironment;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@SpringBootTest(webEnvironment = WebEnvironment.RANDOM_PORT)
@Import({ PostgresTestConfiguration.class, AdminSessionTests.ProbeController.class })
class AdminSessionTests {

	private static final String PASSWORD = "correct-password";

	private static final AtomicInteger usedIps = new AtomicInteger();

	@RestController
	static class ProbeController {

		private final AtomicInteger calls = new AtomicInteger();

		@RequestMapping({ "/admin/probe", "/admin/probe/{a}", "/admin/probe/{a}/{b}", "/admin/probe/{a}/{b}/{c}" })
		String probe() {
			calls.incrementAndGet();
			return "reached";
		}

	}

	@Autowired
	private JdbcTemplate jdbc;

	@MockitoSpyBean
	private AdminAccounts accounts;

	@Autowired
	private ProbeController probe;

	@Value("${local.server.port}")
	private int port;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private final HttpClient client = HttpClient.newHttpClient();

	private String forwardedFor = "203.0.113." + usedIps.incrementAndGet();

	@BeforeEach
	void createAccount() {
		jdbc.update("DELETE FROM admin_accounts");
		accounts.create("minsu", PASSWORD);
		probe.calls.set(0);
	}

	@Test
	void allowsAdminPathsUntilLogout() throws Exception {
		HttpResponse<String> login = login("minsu", PASSWORD);
		expect(login, 200, "{}");
		String cookie = login.headers().firstValue("Set-Cookie").orElseThrow();
		assertThat(cookie.split("; ")).contains("Path=/", "Max-Age=28800", "Secure", "HttpOnly", "SameSite=Strict");

		String session = sessionOf(login);
		expect(send("GET", "/admin/probe", "Cookie", session), 200, "reached");
		expectUnauthorized(send("GET", "/admin/probe;jsessionid=" + session.split("=")[1]));
		expect(send("POST", "/admin/logout", "Cookie", session), 200, "{}");
		expectUnauthorized(send("GET", "/admin/probe", "Cookie", session));
	}

	@Test
	void replacesSessionIdOnLogin() throws Exception {
		String before = sessionOf(login("minsu", PASSWORD));
		HttpResponse<String> second = send("POST", "/admin/login", body("minsu", PASSWORD), "Cookie", before);

		assertThat(sessionOf(second)).isNotEqualTo(before);
		expectUnauthorized(send("GET", "/admin/probe", "Cookie", before));
		expect(send("GET", "/admin/probe", "Cookie", sessionOf(second)), 200, "reached");
	}

	@Test
	void rejectsRequestsWithoutLoginSession() throws Exception {
		expectUnauthorized(send("GET", "/admin/probe"));
		expectUnauthorized(send("GET", "/admin/probe", "X-Server-Secret", serverSecret));
		expectUnauthorized(send("GET", "/admin/login"));
		expectUnauthorized(send("POST", "/admin/logout"));
		expectUnauthorized(send("GET", "/ADMIN/probe"));
		assertThat(probe.calls).hasValue(0);
	}

	@Test
	void doesNotReachAdminPathsThroughAlternativeSpellings() throws Exception {
		List<String> paths = List.of("/admin;x/probe", "/admin/probe;/admin/login", "/%61dmin/probe", "/admin/%70robe",
				"//admin/probe", "/admin//probe", "/admin/login/../probe", "/admin/login;/../probe", "/x/../admin/probe",
				"/admin/probe/x/../../login", "/admin/probe/../login", "/admin/probe/../..", "/admin/probe/..;/..",
				"/admin/probe/%2e%2e/%2e%2e", "/Admin/probe", "/admin%2fprobe", "/admin/probe/");
		for (String path : paths) {
			for (String method : List.of("GET", "POST")) {
				assertThat(send(method, path).statusCode()).as(method + " " + path).isIn(400, 401, 404);
			}
		}
		assertThat(probe.calls).hasValue(0);
	}

	@Test
	void answersUnknownLoginIdLikeWrongPassword() throws Exception {
		HttpResponse<String> wrong = login("minsu", "wrong");
		HttpResponse<String> unknown = login("nobody", "wrong");

		expect(wrong, 401, "{\"code\":\"INVALID_CREDENTIALS\"}");
		expect(unknown, 401, wrong.body());
		assertThat(unknown.headers().map().keySet()).isEqualTo(wrong.headers().map().keySet());
		assertThat(fastestUnknownLogin()).isGreaterThan(20_000_000L);
		expect(send("POST", "/admin/login", "{\"loginId\":\"minsu\"}"), 400, "{\"code\":\"INVALID_REQUEST\"}");
	}

	@Test
	void locksIpAfterFiveFailures() throws Exception {
		failTimes("minsu", 4);
		expect(login("minsu", PASSWORD), 200, "{}");
		failTimes("minsu", 5);
		expectLocked(login("minsu", PASSWORD));

		forwardedFor = "198.51.100.1, " + forwardedFor;
		expectLocked(login("minsu", PASSWORD));
	}

	@Test
	void locksIpForUnknownLoginIdLikeWrongPassword() throws Exception {
		failTimes("nobody", 5);
		expectLocked(login("nobody", "wrong"));
		expectLocked(login("minsu", PASSWORD));
	}

	@Test
	void doesNotLockAccountForOtherIps() throws Exception {
		failTimes("minsu", 5);
		jdbc.update("UPDATE admin_accounts SET failed_count = 5, locked_until = now() + interval '15 minutes'");

		forwardedFor = "198.51.100.2";
		expect(login("minsu", PASSWORD), 200, "{}");
	}

	@Test
	void checksOnlyFivePasswordsWhenRequestsAreConcurrent() {
		List<CompletableFuture<HttpResponse<String>>> requests = new ArrayList<>();
		for (int i = 0; i < 20; i++) {
			requests.add(client.sendAsync(request("POST", "/admin/login", body("minsu", "wrong")), BodyHandlers.ofString()));
		}
		List<Integer> statuses = requests.stream().map(request -> request.join().statusCode()).toList();

		assertThat(Collections.frequency(statuses, 401)).isEqualTo(5);
		assertThat(Collections.frequency(statuses, 429)).isEqualTo(15);
		verify(accounts, times(5)).verify("minsu", "wrong");
	}

	private long fastestUnknownLogin() {
		long fastest = Long.MAX_VALUE;
		for (int i = 0; i < 5; i++) {
			long start = System.nanoTime();
			try {
				accounts.verify("nobody", "wrong");
			}
			catch (ApiException e) {
				fastest = Math.min(fastest, System.nanoTime() - start);
			}
		}
		return fastest;
	}

	private void failTimes(String loginId, int count) throws Exception {
		for (int i = 0; i < count; i++) {
			expect(login(loginId, "wrong"), 401, "{\"code\":\"INVALID_CREDENTIALS\"}");
		}
	}

	private HttpResponse<String> login(String loginId, String password) throws Exception {
		return send("POST", "/admin/login", body(loginId, password));
	}

	private String body(String loginId, String password) {
		return "{\"loginId\":\"%s\",\"password\":\"%s\"}".formatted(loginId, password);
	}

	private HttpResponse<String> send(String method, String path) throws Exception {
		return send(method, path, "{}");
	}

	private HttpResponse<String> send(String method, String path, String header, String value) throws Exception {
		return send(method, path, "{}", header, value);
	}

	private HttpResponse<String> send(String method, String path, String body, String... headers) throws Exception {
		return client.send(request(method, path, body, headers), BodyHandlers.ofString());
	}

	private HttpRequest request(String method, String path, String body, String... headers) {
		HttpRequest.Builder builder = HttpRequest.newBuilder(URI.create("http://localhost:" + port + path))
			.method(method, BodyPublishers.ofString(body))
			.header("Content-Type", "application/json")
			.header("X-Forwarded-For", forwardedFor);
		return headers.length == 0 ? builder.build() : builder.headers(headers).build();
	}

	private String sessionOf(HttpResponse<String> response) {
		List<String> cookies = response.headers().allValues("Set-Cookie");
		assertThat(cookies).hasSize(1);
		return cookies.getFirst().split(";")[0];
	}

	private void expectUnauthorized(HttpResponse<String> response) {
		expect(response, 401, "{\"code\":\"UNAUTHORIZED\"}");
	}

	private void expectLocked(HttpResponse<String> response) {
		expect(response, 429, "{\"code\":\"LOGIN_LOCKED\"}");
	}

	private void expect(HttpResponse<String> response, int status, String body) {
		assertThat(Map.entry(response.statusCode(), response.body())).isEqualTo(Map.entry(status, body));
	}

}
