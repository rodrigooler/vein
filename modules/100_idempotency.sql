CREATE TABLE idempotency_keys (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner        text NOT NULL,
  route        text NOT NULL,
  key_hash     text NOT NULL,
  request_hash text NOT NULL,
  status       integer,
  response_enc text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (owner, route, key_hash)
);
CREATE INDEX idempotency_keys_created_idx ON idempotency_keys (created_at);
ALTER TABLE idempotency_keys ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON idempotency_keys TO vein_tenant USING (owner = app_tenant()) WITH CHECK (owner = app_tenant());
