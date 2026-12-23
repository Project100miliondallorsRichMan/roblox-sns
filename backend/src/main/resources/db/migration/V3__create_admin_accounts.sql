CREATE TABLE admin_accounts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    login_id TEXT NOT NULL UNIQUE CHECK (login_id <> ''),
    password_hash TEXT NOT NULL,
    failed_count INTEGER NOT NULL DEFAULT 0,
    locked_until TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
