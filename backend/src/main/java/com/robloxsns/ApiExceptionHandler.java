package com.robloxsns;

import java.util.Map;

import org.springframework.dao.DataAccessException;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.transaction.TransactionException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.context.request.WebRequest;
import org.springframework.web.servlet.mvc.method.annotation.ResponseEntityExceptionHandler;

@RestControllerAdvice
class ApiExceptionHandler extends ResponseEntityExceptionHandler {

	@ExceptionHandler
	ResponseEntity<Object> handleError(ApiException e) {
		return respond(e.status, HttpHeaders.EMPTY, e.code);
	}

	@ExceptionHandler({ DataAccessException.class, TransactionException.class })
	ResponseEntity<Object> handleDatabaseError(Exception e) {
		logger.error("Database request failed", e);
		return respond(HttpStatus.INTERNAL_SERVER_ERROR, HttpHeaders.EMPTY, "SERVER_ERROR");
	}

	@Override
	protected ResponseEntity<Object> createResponseEntity(Object body, HttpHeaders headers, HttpStatusCode status,
			WebRequest request) {
		if (status.is5xxServerError()) {
			return respond(status, headers, "SERVER_ERROR");
		}
		return respond(status, headers, status.isSameCodeAs(HttpStatus.NOT_FOUND) ? "NOT_FOUND" : "INVALID_REQUEST");
	}

	private ResponseEntity<Object> respond(HttpStatusCode status, HttpHeaders headers, String code) {
		return ResponseEntity.status(status)
			.headers(headers)
			.contentType(MediaType.APPLICATION_JSON)
			.body(Map.of("code", code));
	}

}
