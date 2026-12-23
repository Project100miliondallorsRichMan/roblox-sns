package com.robloxsns;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PostgresTestConfiguration.class)
class BadRequestTests {

	private static final String VALID_BODY = "{\"username\": \"minsu\"}";

	@Autowired
	private MockMvc mvc;

	@Value("${SERVER_SECRET}")
	private String serverSecret;

	@Test
	void rejectsBrokenOrMissingBody() throws Exception {
		for (String body : List.of("{\"username\": ", "")) {
			expectInvalidRequest(request("/api/users/sync", body).header("X-Roblox-User-Id", 1));
		}
	}

	@Test
	void rejectsNonNumericOrMissingUserId() throws Exception {
		expectInvalidRequest(request("/api/users/sync", VALID_BODY).header("X-Roblox-User-Id", "abc"));
		expectInvalidRequest(request("/api/users/sync", VALID_BODY));
	}

	@Test
	void rejectsMissingOrBlankUsername() throws Exception {
		for (String body : List.of("{}", "{\"username\": \"\"}", "{\"username\": \" \"}")) {
			expectInvalidRequest(request("/api/users/sync", body).header("X-Roblox-User-Id", 1));
		}
	}

	@Test
	void keepsNotFoundForUnknownPath() throws Exception {
		mvc.perform(request("/api/unknown", VALID_BODY).header("X-Roblox-User-Id", 1))
			.andExpect(status().isNotFound());
	}

	private MockHttpServletRequestBuilder request(String path, String body) {
		return post(path).header("X-Server-Secret", serverSecret)
			.contentType(MediaType.APPLICATION_JSON)
			.content(body);
	}

	private void expectInvalidRequest(MockHttpServletRequestBuilder request) throws Exception {
		mvc.perform(request)
			.andExpect(status().isBadRequest())
			.andExpect(content().json("{\"code\": \"INVALID_REQUEST\"}", JsonCompareMode.STRICT));
	}

}
