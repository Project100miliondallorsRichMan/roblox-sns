package com.robloxsns;

import org.springframework.http.HttpStatus;

class HandleException extends RuntimeException {

	final HttpStatus status;

	final String code;

	HandleException(HttpStatus status, String code) {
		super(code);
		this.status = status;
		this.code = code;
	}

}
