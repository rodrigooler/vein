-- How people signed in before cyanblood: argon2id, and secrets kept as SHA-256 in hex.
ALTER TABLE members ADD COLUMN password_hash text;
CREATE TABLE sessions (
  token text PRIMARY KEY,
  member_id uuid NOT NULL REFERENCES members(id),
  expires_at timestamptz NOT NULL,
  seen_at timestamptz NOT NULL
);
CREATE TABLE visits_by_link (
  hash text PRIMARY KEY,
  device text NOT NULL,
  member_id uuid NOT NULL REFERENCES members(id),
  expires_at timestamptz NOT NULL
);
CREATE TABLE reset_links (
  token text PRIMARY KEY,
  email text NOT NULL,
  secret text NOT NULL,
  changed_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  used_at timestamptz
);
