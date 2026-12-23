package com.robloxsns;

import static java.util.concurrent.TimeUnit.SECONDS;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;
import java.util.concurrent.CompletableFuture;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.support.TransactionTemplate;

@SpringBootTest
@Import(PostgresTestConfiguration.class)
class NotificationCreateTests {

	private static final long AUTHOR = 5_000_000_000L;

	private static final long ACTOR = 5_000_000_001L;

	private static final long OTHER = 5_000_000_002L;

	@Autowired
	private JdbcTemplate jdbc;

	@Autowired
	private TransactionTemplate transaction;

	@Autowired
	private UserRepository users;

	@Autowired
	private LikeService likes;

	@Autowired
	private CommentService comments;

	@Autowired
	private FollowService follows;

	@Autowired
	private PostService posts;

	private long postId;

	@BeforeEach
	void resetUsersAndPost() {
		deleteUsers();
		for (long id : List.of(AUTHOR, ACTOR, OTHER)) {
			jdbc.update("INSERT INTO users (roblox_user_id, roblox_username, handle) VALUES (?, 'user', ?)", id,
					"user_" + id);
		}
		postId = jdbc.queryForObject(
				"INSERT INTO posts (author_id, post_type, outfit_data) VALUES (?, 'OUTFIT', '{}') RETURNING id",
				Long.class, AUTHOR);
	}

	@AfterEach
	void deleteUsers() {
		jdbc.update("DELETE FROM users");
	}

	@Test
	void notifiesRecipientButNotOwnAction() {
		likes.apply(List.of(like(ACTOR, true), like(AUTHOR, true), like(OTHER, true)));
		comment(ACTOR);
		comment(AUTHOR);
		follows.follow(ACTOR, AUTHOR);

		assertThat(findNotifications()).containsExactlyInAnyOrder(row(ACTOR, "LIKE", postId),
				row(OTHER, "LIKE", postId), row(ACTOR, "COMMENT", postId), row(ACTOR, "FOLLOW", null));
	}

	@Test
	void notifiesOnceForRepeatedLikeAndFollowButEveryComment() {
		for (int i = 0; i < 2; i++) {
			likes.apply(List.of(like(ACTOR, true)));
			likes.apply(List.of(like(ACTOR, true)));
			likes.apply(List.of(like(ACTOR, false)));
			follows.follow(ACTOR, AUTHOR);
			follows.follow(ACTOR, AUTHOR);
			follows.unfollow(ACTOR, AUTHOR);
			comment(ACTOR);
		}
		follows.follow(ACTOR, OTHER);

		assertThat(findNotifications()).containsExactlyInAnyOrder(row(ACTOR, "LIKE", postId),
				row(ACTOR, "FOLLOW", null), row(ACTOR, "COMMENT", postId), row(ACTOR, "COMMENT", postId),
				OTHER + " " + ACTOR + " FOLLOW null");
	}

	@Test
	void doesNotNotifyRejectedActions() {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)", AUTHOR, ACTOR);
		jdbc.update("UPDATE users SET status = 'SUSPENDED' WHERE roblox_user_id = ?", OTHER);

		likes.apply(List.of(like(ACTOR, true), like(OTHER, true)));
		for (long userId : List.of(ACTOR, OTHER)) {
			assertThatThrownBy(() -> comment(userId)).isInstanceOf(ApiException.class);
			assertThatThrownBy(() -> follows.follow(userId, AUTHOR)).isInstanceOf(ApiException.class);
		}

		assertThat(findNotifications()).isEmpty();
	}

	@Test
	void deletesNotificationsWithPost() {
		likes.apply(List.of(like(ACTOR, true)));
		comment(ACTOR);
		follows.follow(ACTOR, AUTHOR);

		posts.delete(AUTHOR, postId);

		assertThat(findNotifications()).containsExactly(row(ACTOR, "FOLLOW", null));
	}

	@Test
	void doesNotWaitWhileRecipientIsWriting() {
		transaction.executeWithoutResult(status -> {
			users.lockHandleState(AUTHOR);
			CompletableFuture<Void> actions = CompletableFuture.runAsync(() -> {
				likes.apply(List.of(like(ACTOR, true)));
				comment(ACTOR);
				follows.follow(ACTOR, AUTHOR);
			});
			assertThat(actions).succeedsWithin(5, SECONDS);
		});

		assertThat(findNotifications()).hasSize(3);
	}

	private LikeChange like(long userId, boolean liked) {
		return new LikeChange(userId, postId, liked);
	}

	private void comment(long userId) {
		jdbc.update("UPDATE users SET last_text_submitted_at = NULL WHERE roblox_user_id = ?", userId);
		comments.create(userId, postId, new CommentRequest("예뻐요"));
	}

	private String row(long actorId, String type, Long postId) {
		return AUTHOR + " " + actorId + " " + type + " " + postId;
	}

	private List<String> findNotifications() {
		return jdbc.query("SELECT * FROM notifications ORDER BY id",
				(rs, row) -> rs.getLong("recipient_id") + " " + rs.getLong("actor_id") + " " + rs.getString("type")
						+ " " + rs.getObject("post_id", Long.class));
	}

}
