package com.robloxsns;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.Base64;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@RestController
class ErasureWebhookController {

	private static final Pattern SIGNATURE = Pattern.compile("t=(\\d{1,10}),v1=(.+)");

	private static final int TOLERANCE_SECONDS = 600;

	private final ErasureService erasure;

	private final JsonMapper json;

	private final SecretKeySpec key;

	ErasureWebhookController(ErasureService erasure, JsonMapper json,
			@Value("${ERASURE_WEBHOOK_SECRET}") String secret) {
		if (secret.isBlank()) {
			throw new IllegalStateException("ERASURE_WEBHOOK_SECRET must not be blank");
		}
		this.erasure = erasure;
		this.json = json;
		this.key = new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256");
	}

	@PostMapping("/webhooks/roblox/erasure")
	Map<String, Object> receive(@RequestHeader(name = "roblox-signature", defaultValue = "") String signature,
			@RequestBody byte[] body) throws GeneralSecurityException {
		if (!isValid(signature, body)) {
			throw new ApiException(HttpStatus.UNAUTHORIZED, "UNAUTHORIZED");
		}
		JsonNode notification = parse(body);
		if (notification.path("EventType").asString("").equals("RightToErasureRequest")) {
			JsonNode userId = notification.path("EventPayload").path("UserId");
			if (!userId.isIntegralNumber() || !userId.canConvertToLong()) {
				throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
			}
			erasure.erase(userId.longValue());
		}
		return Map.of();
	}

	private boolean isValid(String signature, byte[] body) throws GeneralSecurityException {
		Matcher parts = SIGNATURE.matcher(signature);
		if (!parts.matches()
				|| Math.abs(Instant.now().getEpochSecond() - Long.parseLong(parts.group(1))) > TOLERANCE_SECONDS) {
			return false;
		}
		Mac mac = Mac.getInstance("HmacSHA256");
		mac.init(key);
		mac.update((parts.group(1) + ".").getBytes(StandardCharsets.UTF_8));
		return MessageDigest.isEqual(Base64.getEncoder().encode(mac.doFinal(body)),
				parts.group(2).getBytes(StandardCharsets.UTF_8));
	}

	private JsonNode parse(byte[] body) {
		try {
			return json.readTree(body);
		}
		catch (JacksonException e) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
	}

}
