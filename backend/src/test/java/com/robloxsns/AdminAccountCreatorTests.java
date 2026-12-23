package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.test.web.servlet.MockMvc;
import org.testcontainers.postgresql.PostgreSQLContainer;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class AdminAccountCreatorTests {

	private record Result(int exitCode, List<String> lines) {

		List<String> passwords() {
			return lines.stream().filter(line -> line.matches("[A-Za-z0-9_-]{24,}")).toList();
		}

	}

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Autowired
	private PostgreSQLContainer postgres;

	@TempDir
	private Path directory;

	@BeforeEach
	void deleteAccounts() {
		jdbc.update("DELETE FROM admin_accounts");
	}

	@Test
	void printsPasswordOnceAndStoresOnlyItsHash() throws Exception {
		Result result = runApplication("--create-admin=minsu");

		assertThat(result.exitCode()).as(String.join("\n", result.lines())).isZero();
		assertThat(result.passwords()).hasSize(1);
		String password = result.passwords().getFirst();
		assertThat(result.lines()).filteredOn(line -> line.contains(password)).hasSize(1);

		Map<String, Object> account = jdbc.queryForMap("SELECT * FROM admin_accounts");
		assertThat(account).containsEntry("login_id", "minsu");
		assertThat(account.toString()).doesNotContain(password);
		assertThat(new BCryptPasswordEncoder().matches(password, (String) account.get("password_hash"))).isTrue();
		mvc.perform(post("/admin/login").contentType(MediaType.APPLICATION_JSON)
			.content("{\"loginId\":\"minsu\",\"password\":\"" + password + "\"}")).andExpect(status().isOk());
	}

	@Test
	void failsForDuplicateLoginIdWithoutChangingAccount() throws Exception {
		jdbc.update("INSERT INTO admin_accounts (login_id, password_hash) VALUES ('minsu', 'existing')");

		Result result = runApplication("--create-admin=minsu");

		assertThat(result.exitCode()).isEqualTo(1);
		assertThat(String.join("\n", result.lines())).contains("admin_accounts_login_id_key");
		assertThat(result.passwords()).isEmpty();
		assertThat(jdbc.queryForList("SELECT password_hash FROM admin_accounts", String.class))
			.containsExactly("existing");
	}

	@Test
	void failsWithoutLoginId() throws Exception {
		for (String argument : List.of("--create-admin", "--create-admin=")) {
			Result result = runApplication(argument);

			assertThat(result.exitCode()).isEqualTo(1);
			assertThat(String.join("\n", result.lines())).contains("admin_accounts_login_id_check");
			assertThat(result.passwords()).isEmpty();
		}
	}

	private Result runApplication(String argument) throws Exception {
		Path output = directory.resolve("output.txt");
		ProcessBuilder builder = new ProcessBuilder(Path.of(System.getProperty("java.home"), "bin", "java").toString(),
				"-cp", System.getProperty("java.class.path"), RobloxSnsApplication.class.getName(), argument,
				"--spring.main.web-application-type=none")
			.redirectErrorStream(true)
			.redirectOutput(output.toFile());
		builder.environment()
			.putAll(Map.of("DB_URL", postgres.getJdbcUrl(), "DB_USERNAME", postgres.getUsername(), "DB_PASSWORD",
					postgres.getPassword()));
		Process process = builder.start();
		try {
			assertThat(process.waitFor(60, TimeUnit.SECONDS)).isTrue();
		}
		finally {
			process.destroyForcibly();
		}
		return new Result(process.exitValue(), Files.readAllLines(output, StandardCharsets.UTF_8));
	}

}
