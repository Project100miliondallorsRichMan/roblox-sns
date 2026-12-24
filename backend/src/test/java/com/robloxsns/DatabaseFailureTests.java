package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.sql.Connection;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;

import com.github.dockerjava.api.DockerClient;
import com.zaxxer.hikari.HikariDataSource;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.testcontainers.postgresql.PostgreSQLContainer;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
@ExtendWith(OutputCaptureExtension.class)
class DatabaseFailureTests {

	@Autowired
	private MockMvc mvc;

	@Autowired
	private HikariDataSource dataSource;

	@Autowired
	private PostgreSQLContainer postgres;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@Test
	void answersServerErrorBeforeRobloxGivesUp(CapturedOutput output) throws Exception {
		List<Connection> connections = new ArrayList<>();
		try {
			for (int i = 0; i < dataSource.getMaximumPoolSize(); i++) {
				connections.add(dataSource.getConnection());
			}
			expectQuickServerError(post("/api/users/sync").content("{\"username\": \"minsu\"}"));
			assertThat(output).contains("CannotGetJdbcConnectionException");
			expectQuickServerError(patch("/api/users/me/profile").content("{\"bio\": \"hello\"}"));
			assertThat(output).contains("CannotCreateTransactionException");
		}
		finally {
			for (Connection connection : connections) {
				connection.close();
			}
		}
	}

	@Test
	void answersServerErrorWhenDatabaseStopsResponding() throws Exception {
		dataSource.getConnection().close();
		DockerClient docker = postgres.getDockerClient();
		docker.pauseContainerCmd(postgres.getContainerId()).exec();
		try {
			Thread.sleep(1000);
			expectQuickServerError(post("/api/users/sync").content("{\"username\": \"minsu\"}"));
		}
		finally {
			docker.unpauseContainerCmd(postgres.getContainerId()).exec();
		}
	}

	private void expectQuickServerError(MockHttpServletRequestBuilder request) throws Exception {
		long start = System.nanoTime();
		mvc.perform(request.header("X-Server-Secret", serverSecret)
			.header("X-Roblox-User-Id", 1)
			.contentType(MediaType.APPLICATION_JSON))
			.andExpect(status().isInternalServerError())
			.andExpect(content().json("{\"code\": \"SERVER_ERROR\"}", JsonCompareMode.STRICT));
		assertThat(Duration.ofNanos(System.nanoTime() - start)).isLessThan(Duration.ofSeconds(5));
	}

}
