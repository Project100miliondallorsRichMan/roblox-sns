package com.robloxsns;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.test.json.JsonCompareMode;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@ExtendWith(OutputCaptureExtension.class)
class ApiExceptionHandlerTests {

	@RestController
	static class BrokenController {

		@GetMapping("/broken")
		BrokenResponse find() {
			return new BrokenResponse();
		}

	}

	static class BrokenResponse {

		public String getValue() {
			throw new IllegalStateException("secret detail");
		}

	}

	@Test
	void logsErrorsRaisedBySpringWithoutExposingThem(CapturedOutput output) throws Exception {
		MockMvcBuilders.standaloneSetup(new BrokenController())
			.setControllerAdvice(new ApiExceptionHandler())
			.build()
			.perform(get("/broken"))
			.andExpect(status().isInternalServerError())
			.andExpect(content().json("{\"code\": \"SERVER_ERROR\"}", JsonCompareMode.STRICT));

		assertThat(output).containsSubsequence("Request handling failed", "HttpMessageNotWritableException",
				"IllegalStateException: secret detail");
	}

}
