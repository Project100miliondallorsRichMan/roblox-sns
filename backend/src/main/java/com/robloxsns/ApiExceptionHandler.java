package com.robloxsns;

import java.util.Map;

import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MissingRequestHeaderException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;

@RestControllerAdvice
class ApiExceptionHandler {

	@ExceptionHandler
	ResponseEntity<Map<String, String>> handleError(ApiException e) {
		return ResponseEntity.status(e.status).body(Map.of("code", e.code));
	}

	@ExceptionHandler({ HttpMessageNotReadableException.class, MethodArgumentTypeMismatchException.class,
			MissingRequestHeaderException.class })
	ResponseEntity<Map<String, String>> handleMalformedRequest() {
		return ResponseEntity.badRequest().body(Map.of("code", "INVALID_REQUEST"));
	}

}
