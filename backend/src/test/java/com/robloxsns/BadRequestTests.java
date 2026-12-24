package com.robloxsns;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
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
import org.springframework.test.web.servlet.ResultActions;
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
	void rejectsMissingBlankOrNulUsername() throws Exception {
		for (String body : List.of("{}", "{\"username\": \"\"}", "{\"username\": \" \"}",
				"{\"username\": \"a\\u0000b\"}")) {
			expectInvalidRequest(request("/api/users/sync", body).header("X-Roblox-User-Id", 1));
		}
	}

	@Test
	void rejectsNulInLoginId() throws Exception {
		expectInvalidRequest(request("/admin/login", "{\"loginId\": \"a\\u0000b\", \"password\": \"x\"}"));
	}

	@Test
	void sendsCodeForErrorsRaisedBySpring() throws Exception {
		expectError(get("/api/posts").header("X-Server-Secret", serverSecret), 400, "INVALID_REQUEST");
		expectError(get("/api/users").header("X-Server-Secret", serverSecret).header("X-Roblox-User-Id", 1), 400,
				"INVALID_REQUEST");
		expectError(request("/api/unknown", VALID_BODY), 404, "INVALID_REQUEST");
		expectError(request("/api/topics/today", VALID_BODY), 405, "INVALID_REQUEST")
			.andExpect(header().string("Allow", "GET"));
		expectError(get("/api/posts?tab=ALL").header("X-Server-Secret", serverSecret).header("Accept", "image/png"), 406,
				"INVALID_REQUEST");
		expectError(request("/admin/login", "{}").contentType(MediaType.TEXT_PLAIN), 415, "INVALID_REQUEST");
	}

	@Test
	void sendsJsonErrorsRegardlessOfAccept() throws Exception {
		for (String accept : List.of("application/xml", "text/html", "image/png")) {
			expectError(request("/admin/login", "{}").header("Accept", accept), 400, "INVALID_REQUEST");
			expectError(request("/admin/login", "{").header("Accept", accept), 400, "INVALID_REQUEST");
			expectError(request("/api/unknown", VALID_BODY).header("Accept", accept), 404, "INVALID_REQUEST");
		}
	}

	private MockHttpServletRequestBuilder request(String path, String body) {
		return post(path).header("X-Server-Secret", serverSecret)
			.contentType(MediaType.APPLICATION_JSON)
			.content(body);
	}

	private void expectInvalidRequest(MockHttpServletRequestBuilder request) throws Exception {
		expectError(request, 400, "INVALID_REQUEST");
	}

	private ResultActions expectError(MockHttpServletRequestBuilder request, int status, String code) throws Exception {
		return mvc.perform(request)
			.andExpect(status().is(status))
			.andExpect(content().contentType(MediaType.APPLICATION_JSON))
			.andExpect(content().json("{\"code\": \"%s\"}".formatted(code), JsonCompareMode.STRICT));
	}

}
