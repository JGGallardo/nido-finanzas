ALTER TABLE users ADD COLUMN email TEXT;
ALTER TABLE users ADD COLUMN password_hash TEXT;
CREATE UNIQUE INDEX users_email_unique ON users(lower(email)) WHERE deleted_at IS NULL;
CREATE TABLE auth_sessions (
 token_hash TEXT PRIMARY KEY, user_id UUID NOT NULL REFERENCES users(id),
 expires_at TIMESTAMPTZ NOT NULL, last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX auth_sessions_expiry ON auth_sessions(expires_at);
CREATE TABLE household_invitations (
 id UUID PRIMARY KEY, household_id UUID NOT NULL REFERENCES households(id),
 email TEXT NOT NULL, role TEXT NOT NULL CHECK(role IN ('editor','viewer')),
 token_hash TEXT UNIQUE NOT NULL, invited_by UUID NOT NULL REFERENCES users(id),
 expires_at TIMESTAMPTZ NOT NULL, accepted_at TIMESTAMPTZ, revoked_at TIMESTAMPTZ,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX invitations_household ON household_invitations(household_id);
CREATE TABLE auth_rate_limits (key TEXT PRIMARY KEY, attempts INTEGER NOT NULL, expires_at TIMESTAMPTZ NOT NULL);
CREATE TABLE household_commands (
 household_id UUID NOT NULL REFERENCES households(id), request_id UUID NOT NULL,
 user_id UUID NOT NULL REFERENCES users(id), payload_hash TEXT NOT NULL, created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
 PRIMARY KEY(household_id,request_id)
);
