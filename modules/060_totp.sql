CREATE TABLE user_totp_secrets (
  id           bigserial PRIMARY KEY,
  user_id      bigint NOT NULL UNIQUE,
  account_id   bigint NOT NULL REFERENCES accounts (id),
  secret_enc   text,
  last_step    bigint CHECK (last_step >= 0),
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  confirmed_at timestamptz,
  FOREIGN KEY (user_id, account_id) REFERENCES users (id, account_id)
);
CREATE INDEX user_totp_secrets_account_idx ON user_totp_secrets (account_id);

CREATE TABLE user_totp_recovery_codes (
  id         bigserial PRIMARY KEY,
  user_id    bigint NOT NULL,
  account_id bigint NOT NULL REFERENCES accounts (id),
  code_hash  text NOT NULL UNIQUE CHECK (code_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  used_at    timestamptz,
  FOREIGN KEY (user_id, account_id) REFERENCES users (id, account_id)
);
CREATE INDEX user_totp_recovery_user_idx ON user_totp_recovery_codes (user_id);
CREATE INDEX user_totp_recovery_account_idx ON user_totp_recovery_codes (account_id);

CREATE TABLE login_2fa_challenges (
  id              bigserial PRIMARY KEY,
  user_id         bigint NOT NULL,
  account_id      bigint NOT NULL REFERENCES accounts (id),
  token_hash      text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts >= 0),
  created_at      timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz NOT NULL,
  used_at         timestamptz,
  FOREIGN KEY (user_id, account_id) REFERENCES users (id, account_id)
);
CREATE INDEX login_2fa_challenges_user_idx ON login_2fa_challenges (user_id, created_at);
CREATE INDEX login_2fa_challenges_account_idx ON login_2fa_challenges (account_id);

ALTER TABLE user_totp_secrets ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON user_totp_secrets TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));
ALTER TABLE user_totp_recovery_codes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON user_totp_recovery_codes TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));
ALTER TABLE login_2fa_challenges ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON login_2fa_challenges TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));

CREATE FUNCTION login_2fa_challenge_owner(p_token_hash text) RETURNS TABLE (owner text, user_public_id text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
  AS $$ SELECT 'account:' || a.public_id, u.public_id
        FROM public.login_2fa_challenges c JOIN public.users u ON u.id = c.user_id JOIN public.accounts a ON a.id = c.account_id
        WHERE c.token_hash = p_token_hash AND c.used_at IS NULL AND c.expires_at > now()
          AND u.deleted_at IS NULL AND u.status = 'active' AND a.status = 'approved' AND a.deleted_at IS NULL $$;
REVOKE ALL ON FUNCTION login_2fa_challenge_owner(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION login_2fa_challenge_owner(text) TO vein_tenant;

CREATE OR REPLACE FUNCTION console_session_for_token_v2(p_token_hash text)
  RETURNS TABLE (owner text, user_public_id text, role text, two_factor_enrolled boolean)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
  AS $$ SELECT 'account:' || a.public_id, u.public_id, u.role,
          EXISTS (SELECT 1 FROM public.user_totp_secrets t WHERE t.user_id = u.id AND t.confirmed_at IS NOT NULL)
        FROM public.user_sessions s JOIN public.users u ON u.id = s.user_id JOIN public.accounts a ON a.id = s.account_id
        WHERE s.token_hash = p_token_hash AND s.revoked_at IS NULL AND s.expires_at > now()
          AND u.deleted_at IS NULL AND u.status = 'active' AND a.status = 'approved' AND a.deleted_at IS NULL $$;
