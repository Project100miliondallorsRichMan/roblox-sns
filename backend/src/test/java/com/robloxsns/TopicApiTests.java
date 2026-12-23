package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
@Transactional
class TopicApiTests {

	@Autowired
	private MockMvc mvc;

	@Autowired
	private JdbcTemplate jdbc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	private LocalDate today;

	@BeforeEach
	void resetTopics() {
		today = LocalDate.now(ZoneOffset.UTC);
		jdbc.update("DELETE FROM daily_topics");
	}

	@Test
	void returnsOnlyTodaysTopic() throws Exception {
		insertTopic(today.minusDays(1), "어제");
		long id = insertTopic(today, "초록색 코디");
		insertTopic(today.plusDays(1), "내일");

		expectTopic("{\"id\":%d,\"title\":\"초록색 코디\"}".formatted(id));
	}

	@Test
	void returnsNullWhenTodayHasNoTopic() throws Exception {
		insertTopic(today.minusDays(1), "어제");
		insertTopic(today.plusDays(1), "내일");

		expectTopic("null");
	}

	@Test
	void usesUtcDateRegardlessOfDatabaseTimeZone() throws Exception {
		insertTopic(today.minusDays(1), "어제");
		long id = insertTopic(today, "오늘");
		insertTopic(today.plusDays(1), "내일");

		for (String zone : List.of("Pacific/Kiritimati", "Etc/GMT+12")) {
			jdbc.execute("SET LOCAL TIME ZONE '" + zone + "'");
			expectTopic("{\"id\":%d,\"title\":\"오늘\"}".formatted(id));
		}
	}

	@Test
	void rejectsSecondTopicOnSameDate() {
		insertTopic(today, "첫 주제");

		assertThatThrownBy(() -> insertTopic(today, "둘째 주제")).isInstanceOf(DuplicateKeyException.class)
			.hasMessageContaining("daily_topics_topic_date_key");
	}

	private long insertTopic(LocalDate date, String title) {
		return jdbc.queryForObject("INSERT INTO daily_topics (topic_date, title) VALUES (?, ?) RETURNING id",
				Long.class, date, title);
	}

	private void expectTopic(String topic) throws Exception {
		mvc.perform(get("/api/topics/today").header("X-Server-Secret", serverSecret))
			.andExpect(status().isOk())
			.andExpect(content().json("{\"topic\":%s}".formatted(topic), JsonCompareMode.STRICT));
	}

}
