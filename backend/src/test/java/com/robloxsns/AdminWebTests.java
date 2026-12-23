package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpResponse.BodyHandlers;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.SpringBootTest.WebEnvironment;
import org.springframework.context.annotation.Import;

@SpringBootTest(webEnvironment = WebEnvironment.RANDOM_PORT)
@Import(PostgresTestConfiguration.class)
class AdminWebTests {

	@Value("${local.server.port}")
	private int port;

	@Test
	void servesPageWithContentSecurityPolicyWithoutLogin() throws Exception {
		assertThat(get("index.html")).contains("<meta http-equiv=\"Content-Security-Policy\""
				+ " content=\"default-src 'self'; base-uri 'none'; form-action 'none'\">");
	}

	@ParameterizedTest
	@ValueSource(strings = { "index.html", "app.js", "style.css" })
	void containsNeitherServerSecretHeaderNorInnerHtml(String file) throws Exception {
		assertThat(get(file)).isNotBlank().doesNotContainIgnoringCase("X-Server-Secret", "innerHTML");
	}

	private String get(String file) throws Exception {
		HttpRequest request = HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/admin-web/" + file)).build();
		HttpResponse<String> response = HttpClient.newHttpClient().send(request, BodyHandlers.ofString());
		assertThat(response.statusCode()).isEqualTo(200);
		return response.body();
	}

}
