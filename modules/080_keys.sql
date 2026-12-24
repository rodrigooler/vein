CREATE TABLE account_api_keys (
  id               bigserial PRIMARY KEY,
  public_id        text NOT NULL UNIQUE,
  account_id       bigint NOT NULL REFERENCES accounts (id),
  key_hash         text NOT NULL UNIQUE,
  key_prefix       text NOT NULL,
  environment      text NOT NULL DEFAULT 'live' CHECK (environment IN ('live', 'test')),
  name             text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 80),
  scopes           text[] NOT NULL CHECK (cardinality(scopes) >= 1),
  allowlist        text[],
  daily_quota      integer NOT NULL DEFAULT 10000 CHECK (daily_quota > 0),
  per_minute_limit integer NOT NULL DEFAULT 60 CHECK (per_minute_limit > 0),
  usage_day        date,
  usage_count      integer NOT NULL DEFAULT 0,
  last_used_at     timestamptz,
  expires_at       timestamptz,
  rotated_at       timestamptz,
  revoked_at       timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX account_api_keys_account_idx ON account_api_keys (account_id) WHERE revoked_at IS NULL;
ALTER TABLE account_api_keys ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON account_api_keys TO vein_tenant USING (account_id = (SELECT app_account_id())) WITH CHECK (account_id = (SELECT app_account_id()));

CREATE FUNCTION account_key_auth_v2(p_key_hash text)
  RETURNS TABLE (owner text, account_id text, key_id text, key_prefix text, environment text, scopes text[], allowlist text[],
                 daily_quota integer, per_minute_limit integer, expired boolean, revoked boolean)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
  AS $$ SELECT 'account:' || a.public_id, a.public_id, k.public_id, k.key_prefix, k.environment, k.scopes, k.allowlist,
               k.daily_quota, k.per_minute_limit, (k.expires_at IS NOT NULL AND k.expires_at <= now()), (k.revoked_at IS NOT NULL)
        FROM public.account_api_keys k JOIN public.accounts a ON a.id = k.account_id
        WHERE k.key_hash = p_key_hash AND a.status = 'approved' AND a.deleted_at IS NULL $$;
REVOKE ALL ON FUNCTION account_key_auth_v2(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION account_key_auth_v2(text) TO vein_tenant;
