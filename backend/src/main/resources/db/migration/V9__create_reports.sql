CREATE TABLE reports (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reporter_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    target_type TEXT NOT NULL CHECK (target_type IN ('POST', 'COMMENT', 'USER')),
    target_id BIGINT NOT NULL,
    reason TEXT NOT NULL CHECK (reason IN ('INAPPROPRIATE', 'HARASSMENT', 'SPAM', 'PERSONAL_INFO', 'OTHER')),
    status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'ACCEPTED', 'DISMISSED')),
    resolved_by BIGINT REFERENCES admin_accounts ON DELETE SET NULL,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (reporter_id, target_type, target_id)
);

CREATE INDEX reports_target_idx ON reports (target_type, target_id);
