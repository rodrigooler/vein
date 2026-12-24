CREATE TABLE tickets (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  title       text NOT NULL,
  email       text NOT NULL,
  cpf         text,
  priority    text NOT NULL,
  hours       bigint NOT NULL,
  due_on      date,
  status      text NOT NULL DEFAULT 'open',
  reason      text,
  created_at  timestamptz NOT NULL DEFAULT now()
);
