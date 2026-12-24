-- recipient and the sealed columns are emptied by your retention job; a row that ended keeps no text.
CREATE TABLE email_outbox (
  id              bigserial PRIMARY KEY,
  owner           text NOT NULL,
  dedupe_key      text NOT NULL CHECK (length(dedupe_key) BETWEEN 1 AND 200),
  send_key        uuid NOT NULL DEFAULT gen_random_uuid(),
  template        text NOT NULL,
  recipient       text CHECK (recipient ~ '^[^@[:space:]]+@[^@[:space:]]+$'),
  status          text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'sent', 'failed', 'unknown', 'expired')),
  attempts        integer NOT NULL DEFAULT 0,
  next_attempt_at timestamptz NOT NULL DEFAULT now(),
  claim_token     uuid,
  last_error      text,
  provider_id     text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  sent_at         timestamptz,
  request_id      text,
  expires_at      timestamptz,
  payload_enc     text,
  rendered_enc    text,
  UNIQUE (owner, dedupe_key),
  CHECK (recipient IS NOT NULL OR status <> 'pending')
);
CREATE INDEX email_outbox_due_idx ON email_outbox (next_attempt_at) WHERE status = 'pending';
CREATE INDEX email_outbox_retention_idx ON email_outbox (created_at) WHERE status <> 'pending';
REVOKE ALL ON email_outbox FROM vein_tenant;
GRANT INSERT, SELECT (owner, dedupe_key) ON email_outbox TO vein_tenant;
ALTER TABLE email_outbox ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON email_outbox TO vein_tenant USING (owner = app_tenant()) WITH CHECK (owner = app_tenant());
