CREATE TABLE webhook_endpoints (
  id          bigserial PRIMARY KEY,
  public_id   text NOT NULL UNIQUE,
  owner       text NOT NULL,
  environment text NOT NULL DEFAULT 'live' CHECK (environment IN ('live', 'test')),
  url         text NOT NULL CHECK (url LIKE 'https://%'),
  secret      text,
  secret_enc  text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  deleted_at  timestamptz,
  CHECK (secret IS NOT NULL OR secret_enc IS NOT NULL)
);
CREATE INDEX webhook_endpoints_owner_idx ON webhook_endpoints (owner) WHERE deleted_at IS NULL;

CREATE TABLE webhook_deliveries (
  id                    bigserial PRIMARY KEY,
  event_id              text NOT NULL,
  owner                 text NOT NULL,
  endpoint_id           bigint NOT NULL REFERENCES webhook_endpoints (id),
  event_type            text NOT NULL,
  status                text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'delivered', 'failed')),
  attempts              integer NOT NULL DEFAULT 0,
  next_attempt_at       timestamptz NOT NULL DEFAULT now(),
  last_error            text,
  created_at            timestamptz NOT NULL DEFAULT now(),
  delivered_at          timestamptz,
  request_id            text,
  sandbox               boolean NOT NULL DEFAULT false,
  payload_enc           text,
  subject_document_bidx text,
  UNIQUE (event_id, endpoint_id)
);
CREATE INDEX webhook_deliveries_due_idx ON webhook_deliveries (next_attempt_at) WHERE status = 'pending';
CREATE INDEX webhook_deliveries_owner_id_idx ON webhook_deliveries (owner, id DESC);
CREATE INDEX webhook_deliveries_endpoint_idx ON webhook_deliveries (endpoint_id);
ALTER TABLE webhook_endpoints ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON webhook_endpoints TO vein_tenant USING (owner = app_tenant()) WITH CHECK (owner = app_tenant());
ALTER TABLE webhook_deliveries ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON webhook_deliveries TO vein_tenant USING (owner = app_tenant()) WITH CHECK (owner = app_tenant());
