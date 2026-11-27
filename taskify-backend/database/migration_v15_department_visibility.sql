-- Department visibility switch (admin panel On/Off).
-- Additive only: existing departments stay visible by default and no ticket
-- data (including ticket_number) is touched.
ALTER TABLE departments
  ADD COLUMN IF NOT EXISTS is_visible BOOLEAN NOT NULL DEFAULT TRUE;
