package com.robloxsns;

import java.io.IOException;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.servlet.http.HttpSession;

import org.springframework.http.MediaType;
import org.springframework.http.server.PathContainer;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import org.springframework.web.util.pattern.PathPattern;
import org.springframework.web.util.pattern.PathPatternParser;

@Component
class AdminSessionFilter extends OncePerRequestFilter {

	static final String LOGIN_ID = "adminLoginId";

	private final PathPattern adminPaths;

	AdminSessionFilter() {
		PathPatternParser parser = new PathPatternParser();
		parser.setCaseSensitive(false);
		adminPaths = parser.parse("/admin/**");
	}

	@Override
	protected boolean shouldNotFilter(HttpServletRequest request) {
		String uri = request.getRequestURI();
		return !adminPaths.matches(PathContainer.parsePath(uri))
				|| request.getMethod().equals("POST") && uri.equals("/admin/login");
	}

	@Override
	protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
			throws ServletException, IOException {
		HttpSession session = request.getSession(false);
		if (session == null || session.getAttribute(LOGIN_ID) == null) {
			response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
			response.setContentType(MediaType.APPLICATION_JSON_VALUE);
			response.getWriter().write("{\"code\":\"UNAUTHORIZED\"}");
			return;
		}
		chain.doFilter(request, response);
	}

}
