CREATE TABLE quota_meta (
  id         INTEGER PRIMARY KEY CHECK (id = 0),
  quota_salt TEXT NOT NULL
);

CREATE TABLE quotas (
  device_id     TEXT NOT NULL,
  provider      TEXT NOT NULL,
  account_key   TEXT NOT NULL,
  label         TEXT,
  plan          TEXT,
  status        TEXT NOT NULL,
  error_code    TEXT,
  observed_at   TEXT NOT NULL,
  windows_json  TEXT NOT NULL,
  balances_json TEXT NOT NULL,
  updated_at    INTEGER NOT NULL,
  PRIMARY KEY (device_id, provider, account_key)
);
