CREATE TABLE team_invites (
  id              bigserial PRIMARY KEY,
  public_id       text NOT NULL UNIQUE,
  account_id      bigint NOT NULL REFERENCES accounts (id),
  inviter_user_id bigint REFERENCES users (id),
  email           text NOT NULL CHECK (email = lower(email) AND email ~ '^[^@[:space:]]+@[^@[:space:]]+$' AND length(email) <= 254),
  role            text NOT NULL,
  token_hash      text NOT NULL UNIQUE,
  created_at      timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz NOT NULL,
  used_at         timestamptz,
  revoked_at      timestamptz,
  CHECK (used_at IS NULL OR revoked_at IS NULL)
);
CREATE INDEX team_invites_account_idx ON team_invites (account_id) WHERE revoked_at IS NULL;
CREATE UNIQUE INDEX team_invites_pending_email_uidx ON team_invites (account_id, email) WHERE used_at IS NULL AND revoked_at IS NULL;
ALTER TABLE team_invites ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON team_invites TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));

CREATE FUNCTION team_invite_owner(p_token_hash text) RETURNS TABLE (owner text, email_in_use boolean)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
  AS $$ SELECT 'account:' || a.public_id, EXISTS (SELECT 1 FROM public.users u WHERE u.email = i.email AND u.deleted_at IS NULL)
        FROM public.team_invites i JOIN public.accounts a ON a.id = i.account_id
        WHERE i.token_hash = p_token_hash AND i.used_at IS NULL AND i.revoked_at IS NULL AND i.expires_at > now()
          AND a.status = 'approved' AND a.deleted_at IS NULL $$;
REVOKE ALL ON FUNCTION team_invite_owner(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION team_invite_owner(text) TO vein_tenant;
