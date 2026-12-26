-- A database that was there before cyanblood: keys that are uuids or two columns, jsonb, int, soft delete.
CREATE TABLE members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  token text NOT NULL UNIQUE,
  referred_by uuid REFERENCES members(id),
  deleted_at timestamptz
);
CREATE TABLE prefs (
  member_id uuid PRIMARY KEY REFERENCES members(id),
  sizes jsonb NOT NULL DEFAULT '[]',
  department text NOT NULL DEFAULT '',
  opt_out boolean NOT NULL DEFAULT false,
  most_cents int NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL
);
CREATE TABLE favorites (
  member_id uuid NOT NULL REFERENCES members(id),
  product_id text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  PRIMARY KEY (member_id, product_id)
);
CREATE TABLE dismissed (
  member_id uuid NOT NULL REFERENCES members(id),
  product_id text NOT NULL,
  PRIMARY KEY (member_id, product_id)
);
CREATE TABLE alerts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  member_id uuid NOT NULL REFERENCES members(id),
  kind text NOT NULL CHECK (kind IN ('brand', 'search')),
  filter jsonb NOT NULL DEFAULT '{}',
  max_cents int NOT NULL DEFAULT 0,
  starts_on date,
  seen_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
-- Names that are words of SQL, and a time of the database in the key.
CREATE TABLE "order" (
  at timestamptz NOT NULL DEFAULT now(),
  "user" text NOT NULL,
  note text NOT NULL DEFAULT '',
  PRIMARY KEY (at, "user") INCLUDE (note)
);
