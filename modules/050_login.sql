CREATE TABLE users (
  id            bigserial PRIMARY KEY,
  public_id     text NOT NULL UNIQUE,
  account_id    bigint NOT NULL REFERENCES accounts (id),
  email         text NOT NULL CHECK (email = lower(email) AND email ~ '^[^@[:space:]]+@[^@[:space:]]+$' AND length(email) <= 254),
  name          text CHECK (name IS NULL OR length(name) BETWEEN 1 AND 200),
  password_hash text,
  role          text NOT NULL DEFAULT 'owner',
  status        text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'disabled')),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  deleted_at    timestamptz,
  UNIQUE (id, account_id)
);
-- Login names no account, so an e-mail belongs to one person across all of them.
CREATE UNIQUE INDEX users_email_live_idx ON users (email) WHERE deleted_at IS NULL;
CREATE INDEX users_account_idx ON users (account_id) WHERE deleted_at IS NULL;

CREATE TABLE user_sessions (
  id         bigserial PRIMARY KEY,
  user_id    bigint NOT NULL,
  account_id bigint NOT NULL REFERENCES accounts (id),
  token_hash text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  FOREIGN KEY (user_id, account_id) REFERENCES users (id, account_id)
);
CREATE INDEX user_sessions_user_idx ON user_sessions (user_id) WHERE revoked_at IS NULL;

CREATE TABLE password_reset_tokens (
  id         bigserial PRIMARY KEY,
  user_id    bigint NOT NULL,
  account_id bigint NOT NULL REFERENCES accounts (id),
  token_hash text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  used_at    timestamptz,
  FOREIGN KEY (user_id, account_id) REFERENCES users (id, account_id)
);
CREATE INDEX password_reset_tokens_user_idx ON password_reset_tokens (user_id) WHERE used_at IS NULL;

ALTER TABLE users ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON users TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));
ALTER TABLE user_sessions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON user_sessions TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));
ALTER TABLE password_reset_tokens ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON password_reset_tokens TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));

-- A request does not read password_hash: only console_user_for_email returns it.
REVOKE ALL ON users, user_sessions, password_reset_tokens FROM vein_tenant;
GRANT SELECT (id, public_id, account_id, email, name, role, status, created_at, updated_at, deleted_at) ON users TO vein_tenant;
GRANT INSERT (public_id, account_id, email, name, role, password_hash), UPDATE (email, name, role, status, password_hash, updated_at, deleted_at) ON users TO vein_tenant;
GRANT SELECT, INSERT, UPDATE (revoked_at) ON user_sessions TO vein_tenant;
GRANT SELECT, INSERT, UPDATE (used_at) ON password_reset_tokens TO vein_tenant;

-- These run before the account is known. Each takes an exact e-mail or token hash and gives one row, so a request can never list the people of others.
CREATE FUNCTION console_user_for_email(p_email text)
  RETURNS TABLE (user_id bigint, user_public_id text, owner text, email text, name text, role text, password_hash text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
  AS $$ SELECT u.id, u.public_id, 'account:' || a.public_id, u.email, u.name, u.role, u.password_hash
        FROM public.users u JOIN public.accounts a ON a.id = u.account_id
        WHERE u.email = lower(p_email) AND u.deleted_at IS NULL AND u.status = 'active' AND a.status = 'approved' AND a.deleted_at IS NULL
        LIMIT 1 $$;
CREATE FUNCTION console_session_for_token_v2(p_token_hash text)
  RETURNS TABLE (owner text, user_public_id text, role text, two_factor_enrolled boolean)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
  AS $$ SELECT 'account:' || a.public_id, u.public_id, u.role, false
        FROM public.user_sessions s JOIN public.users u ON u.id = s.user_id JOIN public.accounts a ON a.id = s.account_id
        WHERE s.token_hash = p_token_hash AND s.revoked_at IS NULL AND s.expires_at > now()
          AND u.deleted_at IS NULL AND u.status = 'active' AND a.status = 'approved' AND a.deleted_at IS NULL $$;
CREATE FUNCTION password_reset_owner(p_token_hash text) RETURNS text
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
  AS $$ SELECT 'account:' || a.public_id
        FROM public.password_reset_tokens t JOIN public.users u ON u.id = t.user_id JOIN public.accounts a ON a.id = t.account_id
        WHERE t.token_hash = p_token_hash AND t.used_at IS NULL AND t.expires_at > now()
          AND u.deleted_at IS NULL AND u.status = 'active' AND a.status = 'approved' AND a.deleted_at IS NULL $$;
REVOKE ALL ON FUNCTION console_user_for_email(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION console_user_for_email(text) TO vein_tenant;
REVOKE ALL ON FUNCTION console_session_for_token_v2(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION console_session_for_token_v2(text) TO vein_tenant;
REVOKE ALL ON FUNCTION password_reset_owner(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION password_reset_owner(text) TO vein_tenant;
