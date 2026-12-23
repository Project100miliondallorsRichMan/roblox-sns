package com.robloxsns;

import java.time.LocalDate;

import com.fasterxml.jackson.annotation.JsonFormat;
import com.fasterxml.jackson.annotation.OptBoolean;

record AdminTopicRequest(@JsonFormat(lenient = OptBoolean.FALSE) LocalDate topicDate, String title) {
}
