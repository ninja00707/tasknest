-- ============================================================
-- Migration v16: notification / realtime / project deploy catch-up
-- ============================================================
-- Safe, additive migration for an existing live database.
--
-- What this migration DOES:
--   * Adds missing schema required by the current backend.
--   * Makes notifications.ticket_id nullable so project/task
--     notifications can be stored without a ticket row.
--   * Ensures the event outbox, project, dispute and ticket-member
--     tables/indexes exist.
--   * Ensures ticket_number_seq and task_number_seq exist and are
--     positioned safely for future inserts.
--
-- What this migration deliberately NEVER does:
--   * It never updates tickets.ticket_number.
--   * It never renumbers existing tickets or project tasks.
--   * It never deletes or rewrites business data.
--   * It does not run migration_v14_task_number.sql.
--
-- Run from taskify-backend/:
--   node database/run_migration.js database/migration_v16_notifications_deploy.sql
--
-- Safe to re-run: all object creation is IF NOT EXISTS / guarded.
-- ============================================================

BEGIN;

-- ── 1. users: catch-up columns used by current auth/admin code ─────────────
ALTER TABLE users ADD COLUMN IF NOT EXISTS code VARCHAR(20);
ALTER TABLE users ADD COLUMN IF NOT EXISTS reset_token VARCHAR(10);
ALTER TABLE users ADD COLUMN IF NOT EXISTS reset_token_expires TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN IF NOT EXISTS must_reset_password BOOLEAN DEFAULT FALSE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS last_active TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN IF NOT EXISTS reports_to INT REFERENCES users(id);
ALTER TABLE users ADD COLUMN IF NOT EXISTS designation VARCHAR(200);
ALTER TABLE users ADD COLUMN IF NOT EXISTS see_all_companies BOOLEAN DEFAULT FALSE;

-- ── 2. departments: sharing + visibility ───────────────────────────────────
ALTER TABLE departments ADD COLUMN IF NOT EXISTS is_shared BOOLEAN DEFAULT FALSE;
ALTER TABLE departments ADD COLUMN IF NOT EXISTS is_visible BOOLEAN NOT NULL DEFAULT TRUE;

-- ── 3. notifications: project/task events use ticket_id = NULL ────────────
CREATE TABLE IF NOT EXISTS notifications (
  id         SERIAL PRIMARY KEY,
  user_id    INT         NOT NULL REFERENCES users(id),
  ticket_id  INT         REFERENCES tickets(id),
  message    TEXT        NOT NULL,
  is_read    BOOLEAN     DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Required for PROJECT_CREATED / PROJECT_TASK_UPDATED etc.
ALTER TABLE notifications ALTER COLUMN ticket_id DROP NOT NULL;

CREATE INDEX IF NOT EXISTS idx_notifications
  ON notifications(user_id, is_read);

-- ── 4. realtime outbox (ticket events) ─────────────────────────────────────
CREATE TABLE IF NOT EXISTS event_outbox (
  id BIGSERIAL PRIMARY KEY,
  event_type VARCHAR(100) NOT NULL,
  ticket_id INT NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
  parent_ticket_id INT REFERENCES tickets(id) ON DELETE CASCADE,
  payload JSONB NOT NULL DEFAULT '{}',
  version BIGINT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  processed_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_event_outbox_unprocessed
  ON event_outbox(created_at)
  WHERE processed_at IS NULL;

-- ── 5. disputes ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS ticket_disputes (
  id BIGSERIAL PRIMARY KEY,
  ticket_id INT NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
  raised_by_id INT NOT NULL REFERENCES users(id),
  reason VARCHAR(50) NOT NULL,
  description TEXT NOT NULL,
  status VARCHAR(30) NOT NULL DEFAULT 'open',
  assigned_reviewer_id INT REFERENCES users(id),
  resolution_notes TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  resolved_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_ticket_disputes_ticket
  ON ticket_disputes(ticket_id);
CREATE INDEX IF NOT EXISTS idx_ticket_disputes_status
  ON ticket_disputes(status, created_at DESC);

CREATE TABLE IF NOT EXISTS dispute_activities (
  id BIGSERIAL PRIMARY KEY,
  dispute_id INT NOT NULL REFERENCES ticket_disputes(id) ON DELETE CASCADE,
  action VARCHAR(50) NOT NULL,
  actor_id INT NOT NULL REFERENCES users(id),
  actor_name VARCHAR(200),
  note TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_dispute_activities_dispute
  ON dispute_activities(dispute_id, created_at DESC);

-- ── 6. projects ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS projects (
  id SERIAL PRIMARY KEY,
  name VARCHAR(255) NOT NULL,
  description TEXT NOT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'planned'
    CHECK (status IN ('planned','in_progress','on_hold','completed')),
  priority VARCHAR(20) NOT NULL DEFAULT 'medium'
    CHECK (priority IN ('low','medium','high','urgent')),
  project_code VARCHAR(50),
  created_by_id INT NOT NULL REFERENCES users(id),
  created_by_dept INT NOT NULL REFERENCES departments(id),
  company_id INT NOT NULL REFERENCES companies(id),
  start_date DATE,
  end_date DATE,
  progress INT NOT NULL DEFAULT 0
    CHECK (progress >= 0 AND progress <= 100),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  version BIGINT
);

ALTER TABLE projects ADD COLUMN IF NOT EXISTS project_code VARCHAR(50);
ALTER TABLE projects ADD COLUMN IF NOT EXISTS version BIGINT;

CREATE TABLE IF NOT EXISTS project_departments (
  id SERIAL PRIMARY KEY,
  project_id INT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  department_id INT NOT NULL REFERENCES departments(id),
  UNIQUE(project_id, department_id)
);

CREATE TABLE IF NOT EXISTS project_members (
  id SERIAL PRIMARY KEY,
  project_id INT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id INT NOT NULL REFERENCES users(id),
  role VARCHAR(20) NOT NULL DEFAULT 'member'
    CHECK (role IN ('lead','member')),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(project_id, user_id)
);

CREATE TABLE IF NOT EXISTS project_observers (
  id SERIAL PRIMARY KEY,
  project_id INT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id INT NOT NULL REFERENCES users(id),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(project_id, user_id)
);

CREATE TABLE IF NOT EXISTS project_tasks (
  id SERIAL PRIMARY KEY,
  project_id INT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  title VARCHAR(255) NOT NULL,
  description TEXT NOT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'todo'
    CHECK (status IN ('todo','in_progress','in_review','done')),
  priority VARCHAR(20) NOT NULL DEFAULT 'medium'
    CHECK (priority IN ('low','medium','high','urgent')),
  assigned_to_id INT REFERENCES users(id),
  assigned_dept_id INT REFERENCES departments(id),
  progress INT NOT NULL DEFAULT 0
    CHECK (progress >= 0 AND progress <= 100),
  due_date DATE,
  created_by_id INT NOT NULL REFERENCES users(id),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  version BIGINT
);

ALTER TABLE project_tasks ADD COLUMN IF NOT EXISTS assigned_to_id INT REFERENCES users(id);
ALTER TABLE project_tasks ADD COLUMN IF NOT EXISTS assigned_dept_id INT REFERENCES departments(id);
ALTER TABLE project_tasks ADD COLUMN IF NOT EXISTS progress INT DEFAULT 0;
ALTER TABLE project_tasks ADD COLUMN IF NOT EXISTS due_date DATE;
ALTER TABLE project_tasks ADD COLUMN IF NOT EXISTS version BIGINT;

CREATE TABLE IF NOT EXISTS project_task_comments (
  id SERIAL PRIMARY KEY,
  task_id INT NOT NULL REFERENCES project_tasks(id) ON DELETE CASCADE,
  user_id INT NOT NULL REFERENCES users(id),
  message TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS project_task_logs (
  id SERIAL PRIMARY KEY,
  task_id INT NOT NULL REFERENCES project_tasks(id) ON DELETE CASCADE,
  acted_by_id INT NOT NULL REFERENCES users(id),
  action VARCHAR(50) NOT NULL,
  old_value TEXT,
  new_value TEXT,
  note TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE project_task_logs ADD COLUMN IF NOT EXISTS action VARCHAR(50);
ALTER TABLE project_task_logs ADD COLUMN IF NOT EXISTS old_value TEXT;
ALTER TABLE project_task_logs ADD COLUMN IF NOT EXISTS new_value TEXT;
ALTER TABLE project_task_logs ADD COLUMN IF NOT EXISTS note TEXT;

-- ── 7. tickets: project + archive + realtime columns ──────────────────────
ALTER TABLE tickets ADD COLUMN IF NOT EXISTS ticket_number VARCHAR(50);
ALTER TABLE tickets ADD COLUMN IF NOT EXISTS version BIGINT;
ALTER TABLE tickets ADD COLUMN IF NOT EXISTS archived_at TIMESTAMPTZ;
ALTER TABLE tickets ADD COLUMN IF NOT EXISTS project_id INT
  REFERENCES projects(id) ON DELETE SET NULL;

ALTER TABLE sub_ticket_departments ADD COLUMN IF NOT EXISTS version BIGINT;

-- ── 8. project task members (Trello-style assignees) ───────────────────────
CREATE TABLE IF NOT EXISTS ticket_members (
  id          SERIAL PRIMARY KEY,
  ticket_id   INT NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
  user_id     INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  added_by_id INT REFERENCES users(id),
  created_at  TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(ticket_id, user_id)
);

-- ── 9. sequences: create/move forward only, never renumber tickets ────────
CREATE SEQUENCE IF NOT EXISTS ticket_number_seq START 1;
CREATE SEQUENCE IF NOT EXISTS task_number_seq START 0 MINVALUE 0;

DO $$
DECLARE
  max_no BIGINT;
  seq_last BIGINT;
  seq_called BOOLEAN;
  next_called BOOLEAN;
BEGIN
  -- Keep the regular ticket series ahead of existing UMP-TKQ numbers.
  SELECT MAX(SUBSTRING(ticket_number FROM '^UMP-TKQ-([0-9]+)$')::BIGINT)
    INTO max_no
  FROM tickets
  WHERE ticket_number ~ '^UMP-TKQ-[0-9]+$';

  SELECT last_value, is_called
    INTO seq_last, seq_called
  FROM ticket_number_seq;

  next_called := CASE
    WHEN max_no IS NOT NULL THEN TRUE
    ELSE seq_called OR seq_last > 0
  END;

  PERFORM setval(
    'ticket_number_seq',
    GREATEST(COALESCE(max_no, 0), seq_last),
    next_called
  );
END $$;

DO $$
DECLARE
  max_no BIGINT;
  seq_last BIGINT;
  seq_called BOOLEAN;
  next_called BOOLEAN;
BEGIN
  -- Keep the project-task series ahead of existing UMP-TA numbers.
  SELECT MAX(SUBSTRING(ticket_number FROM '^UMP-TA-([0-9]+)$')::BIGINT)
    INTO max_no
  FROM tickets
  WHERE ticket_number ~ '^UMP-TA-[0-9]+$';

  SELECT last_value, is_called
    INTO seq_last, seq_called
  FROM task_number_seq;

  next_called := CASE
    WHEN max_no IS NOT NULL THEN TRUE
    ELSE seq_called OR seq_last > 0
  END;

  PERFORM setval(
    'task_number_seq',
    GREATEST(COALESCE(max_no, 0), seq_last),
    next_called
  );
END $$;

-- ── 10. indexes ────────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_tickets_project_id
  ON tickets(project_id);
CREATE INDEX IF NOT EXISTS idx_tickets_archived
  ON tickets(project_id) WHERE archived_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_projects_status     ON projects(status);
CREATE INDEX IF NOT EXISTS idx_projects_company    ON projects(company_id);
CREATE INDEX IF NOT EXISTS idx_projects_created_by ON projects(created_by_id);
CREATE INDEX IF NOT EXISTS idx_proj_depts_project  ON project_departments(project_id);
CREATE INDEX IF NOT EXISTS idx_proj_depts_dept     ON project_departments(department_id);
CREATE INDEX IF NOT EXISTS idx_proj_members_project ON project_members(project_id);
CREATE INDEX IF NOT EXISTS idx_proj_members_user   ON project_members(user_id);
CREATE INDEX IF NOT EXISTS idx_proj_obs_project    ON project_observers(project_id);
CREATE INDEX IF NOT EXISTS idx_proj_obs_user       ON project_observers(user_id);
CREATE INDEX IF NOT EXISTS idx_proj_tasks_project  ON project_tasks(project_id);
CREATE INDEX IF NOT EXISTS idx_proj_tasks_status   ON project_tasks(status);
CREATE INDEX IF NOT EXISTS idx_proj_tasks_assignee ON project_tasks(assigned_to_id);
CREATE INDEX IF NOT EXISTS idx_proj_comments_task  ON project_task_comments(task_id);
CREATE INDEX IF NOT EXISTS idx_proj_logs_task      ON project_task_logs(task_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_ticket_members_ticket ON ticket_members(ticket_id);
CREATE INDEX IF NOT EXISTS idx_ticket_members_user   ON ticket_members(user_id);

COMMIT;
