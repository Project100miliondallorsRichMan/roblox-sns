package com.robloxsns;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.web.servlet.FilterRegistration;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

@Component
@FilterRegistration(urlPatterns = "/api/*")
class ServerSecretFilter extends OncePerRequestFilter {

	private final byte[] serverSecret;

	ServerSecretFilter(@Value("${SERVER_SECRET}") String serverSecret) {
		if (serverSecret.isBlank()) {
			throw new IllegalStateException("SERVER_SECRET must not be blank");
		}
		this.serverSecret = serverSecret.getBytes(StandardCharsets.UTF_8);
	}

	@Override
	protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
			throws ServletException, IOException {
		String secret = request.getHeader("X-Server-Secret");
		if (secret == null || !MessageDigest.isEqual(serverSecret, secret.getBytes(StandardCharsets.UTF_8))) {
			response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
			response.setContentType(MediaType.APPLICATION_JSON_VALUE);
			response.getWriter().write("{\"code\":\"UNAUTHORIZED\"}");
			return;
		}
		chain.doFilter(request, response);
	}

}
