# TaskNest — Live Update Runbook (v10 → v16)

Use this when replacing a running production install with a newer build.
Branch: `development_0.0.4_MNM` · commits: `3624580` + latest verified build.

---

## 0. What this release actually needs

### Database migrations (the only hard requirement)

| File | What it adds | Needed for |
|---|---|---|
| `migration_v10_projects.sql` | `projects`, `project_departments`, `project_members`, `project_observers`, `project_tasks`, `project_task_comments`, `project_task_logs` | Projects module |
| `migration_v11_project_tickets.sql` | `tickets.project_id` + index | Tickets on project board |
| `migration_v12_ticket_members.sql` | `ticket_members` table | Multi-assignee tasks |
| `migration_v13_ticket_archived.sql` | `tickets.archived_at` + partial index | Archive card |
| `migration_v14_task_number.sql` | `task_number_seq` + **renumbers existing project tickets** | ❌ never run on live |
| `migration_v14_task_number_sequence_only.sql` | `task_number_seq` only — **no ticket numbers touched** | ✅ run this on live |
| `migration_v15_department_visibility.sql` | `departments.is_visible` (all existing departments stay visible) | Admin On/Off private-department switch |
| `migration_v16_notifications_deploy.sql` | Safe combined catch-up: nullable `notifications.ticket_id`, outbox, projects, disputes, ticket members, visibility, sequences | Existing DB that may be behind, including project/task notifications |
| `migration_v7..v9` | outbox / disputes / catch-up columns | Only if never applied |

There is **no new migration for the “last moved by” work** — it reads
`project_task_logs`, which v10 already creates.

All of `v10→v13` are additive and re-runnable (`IF NOT EXISTS` / guarded
`UPDATE`).

For an existing server that may be missing some of the above, the single safe
catch-up is `migration_v16_notifications_deploy.sql`. It is idempotent, does
**not** update `tickets.ticket_number`, and includes the live-safe
`task_number_seq` sequence logic. It can be run instead of applying v7→v15 one
by one.

> **Live ticket numbers are frozen.** Do **not** run
> `migration_v14_task_number.sql` on production — it rewrites
> `tickets.ticket_number` for every project-linked ticket to `UMP-TA-###`.
> Run `migration_v14_task_number_sequence_only.sql` instead: it only creates
> the `task_number_seq` sequence the API needs for *new* project tasks, sets it
> past the highest existing `UMP-TA-###` value, and leaves every existing
> ticket number untouched.

### Verify what is missing before touching anything (read-only)

```bash
cd taskify-backend

# Linux/macOS (loads .env.production for this process only)
NODE_ENV=production DOTENV_CONFIG_PATH=.env.production \
  node -r dotenv/config database/check_schema.js

# Windows PowerShell
$env:NODE_ENV='production'; $env:DOTENV_CONFIG_PATH='.env.production'
node -r dotenv/config database/check_schema.js
```

Output is `OK` / `MISSING` per table, column, sequence, index, plus the exact
migration command for anything missing. Or with psql:

```bash
psql "$DATABASE_URL" -f database/preflight_check.sql
```

> Gotcha: `database/db.js` only reads `.env`. If the server has
> `.env.production` but no `.env`, the preload above (`-r dotenv/config` with
> `DOTENV_CONFIG_PATH`) is required, otherwise the check connects to the wrong
> database.

---

## 1. Backup (do not skip)

```bash
pg_dump -Fc -h <host> -U <user> <db> > taskify_$(date +%Y%m%d_%H%M).dump
```

Their Windows helper: `taskify-backend/database/backup.ps1`.
Also copy the current server `taskify-backend/` folder and web root to a
`_backup_<date>` directory for rollback.

---

## 2. Apply migrations, in order

```bash
cd taskify-backend

# safer: one transaction per file, stop on first error
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 --single-transaction -f database/migration_v10_projects.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 --single-transaction -f database/migration_v11_project_tickets.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 --single-transaction -f database/migration_v12_ticket_members.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 --single-transaction -f database/migration_v13_ticket_archived.sql
# live-safe: creates the sequence only, never touches existing ticket numbers
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 --single-transaction -f database/migration_v14_task_number_sequence_only.sql
# additive admin visibility switch: does not change ticket data
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 --single-transaction -f database/migration_v15_department_visibility.sql
```

Or the project runner (no implicit transaction — run one file at a time and
watch for errors):

```bash
node database/run_migration.js database/migration_v10_projects.sql
```

If the server database may be behind (including the project/task notification
change), run the single safe catch-up instead:

```bash
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/migration_v16_notifications_deploy.sql
```

It wraps its own transaction, is re-runnable, and never changes existing
`ticket_number` values.

Re-run `check_schema.js` afterwards; it must print `✓ Schema complete`.

---

## 3. Deploy backend

1. Stop or keep the old process running until the new folder is ready.
2. Copy the backend **source**, but **not** `node_modules`, `logs`, `.env`,
   `.env.production`, `.env.development` (keep the server's own secrets).
3. Install dependencies on the server (OS-specific binaries: `bcrypt`,
   `ioredis`, etc.):

   ```bash
   npm ci --omit=dev
   ```

4. Restart with PM2:

   ```bash
   pm2 reload ecosystem.config.js --env production   # zero-downtime
   pm2 save
   pm2 status
   ```

5. `WORKERS` may be greater than 1. The outbox processor now claims rows with
   `FOR UPDATE SKIP LOCKED`, so parallel workers cannot emit the same event
   twice. No single-worker workaround or extra migration is required.

---

## 4. Deploy the Flutter web build — runtime environment auto-detects

`lib/env.dart` no longer hardcodes `isLive = false`. It checks
`html.window.location.hostname` in the browser at runtime:

| Hostname | API base | Socket URL |
|---|---|---|
| `localhost` / `127.0.0.1` | `http://localhost:5050/api/` | `http://localhost:5050` |
| anything else (deployed HTTPS) | same-origin `/api/` | same-origin `/socket.io/` |

The compiled JS still contains the literal `http://localhost:5050` string as
the dead local-development branch. That is expected. Do **not** use the old
`grep -c "localhost:5050" build/web/main.dart.js # should be 0` check. Verify
the runtime detection instead:

```bash
grep -F "window.location.hostname" build/web/main.dart.js   # should be present
```

`Env.isLive` can still be overridden in code if necessary.
`Env.socketHostOverride` should stay `null` on the deployed site so sockets use
`window.location.origin`; set it only if the public hostname cannot resolve and
you must force a fixed socket host.

Build and copy:

```bash
flutter build web --release --no-wasm-dry-run
# copy build/web/* to the web root (nginx/IIS/Firebase)
```

The web server **must** reverse-proxy both paths because the deployed build is
same-origin:

| Path | Target |
|---|---|
| `/api/*` | `http://127.0.0.1:5050` |
| `/socket.io/*` | `http://127.0.0.1:5050` **with HTTP/1.1 Upgrade → WebSocket** |
| `/icons/Icon-192.png` | served locally from `build/web/icons/` over HTTPS |

nginx example:

```nginx
location /api/ {
    proxy_pass http://127.0.0.1:5050;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}

location /socket.io/ {
    proxy_pass http://127.0.0.1:5050;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_read_timeout 3600s;
}

location = /flutter_service_worker.js {
    add_header Cache-Control "no-cache, no-store, must-revalidate";
}
```

For IIS, enable ARR proxying and the WebSocket protocol for the `/socket.io/`
rule, forward `X-Forwarded-For`/`X-Forwarded-Proto`, and keep the rule scoped to
the same site that serves the Flutter build. Do not rewrite sockets to a
different origin unless using `Env.socketHostOverride`.

Users with an old cached build may still call `localhost:5050`; hard refresh
(and keep the service-worker `no-cache` rule) so they pick up the new build.

---

## 5. Environment checklist on the server

- `.env` **wins over** `.env.production` when both exist (dotenv does not
  override already-set vars, and `app.js` loads `.env` first). Keep only what
  you intend.
- Required: `DB_*`, `JWT_SECRET`, `PORT`, `NODE_ENV=production`.
- Optional but recommended: `REDIS_HOST`/`REDIS_PORT` (cache + BullMQ; without
  it the app falls back to in-memory, which is fine but per-worker).
- `RATE_LIMIT_MAX` (default 300/min). `app.js` sets `app.set('trust proxy', 1)`,
  so the proxy must forward `X-Forwarded-For`; if there are two trusted proxy
  hops, raise the trust-proxy count to match instead of trusting all proxies.
- Do not reduce `DB_POOL_MAX` below workers × expected concurrency.

---

## 6. Post-deploy smoke tests

1. `GET /health` and `/api/health` return `ok` from the **public HTTPS host**
   (not `localhost:5050`).
2. Verify the proxy from a client browser:
   - `https://<host>/socket.io/?EIO=4&transport=polling` returns a Socket.IO
     handshake (`0{"sid":...}`), not a 404/HTML page.
   - In DevTools → Network, the socket request upgrades to `101 Switching
     Protocols` and stays connected. If it only polls, fix the IIS/nginx
     WebSocket upgrade rule before testing notifications.
3. Login with email + code users; verify token works and the URL stays on the
   deployed hostname.
4. Open two browsers (two users/departments); both sockets connect
   (`[Socket] User X connected` in backend logs).
5. Enable desktop notifications in one browser: the in-app banner offers
   **Enable desktop notifications**; clicking it must set Chrome permission to
   `granted` on the HTTPS origin. If it was previously denied, reset it in
   `chrome://settings/content/notifications` and reload.
6. From the other user, trigger a ticket event (assign/status/update) → verify:
   - in-app toast appears;
   - unread count increments;
   - a native Chrome desktop notification appears with title/body such as
     `Ticket assigned #…`;
   - clicking the native notification marks that notification read and opens
     `/ticket/{id}`.
7. Trigger a project/task event → verify the same native toast/click behavior
   except the click opens `/projects`. The emitted payload must include
   `notificationId`, and the DB row must have `ticket_id = NULL`:
   ```sql
   SELECT id, user_id, ticket_id, message
   FROM notifications
   ORDER BY id DESC
   LIMIT 10;
   ```
8. Create a project, add member + observer:
   - member can drag a card, observer cannot;
   - card shows “Last moved by …”, timeline shows the actor.
9. Verify `/api/notifications` unread count and mark-as-read still work.
10. Check `event_outbox` drain:
    ```sql
    SELECT count(*) FROM event_outbox WHERE processed_at IS NULL;
    ```
    It should stay near zero and *not* produce duplicate notification rows even
    with `WORKERS > 1`.
11. `pm2 logs tasknest-api --lines 100` — no migration/`JWT_SECRET` errors.
12. Admin panel → Departments: toggle one department OFF; it must disappear from
    non-admin department dropdowns/project directory but stay visible in the
    admin list, and its existing tickets must remain visible. Toggle it back ON.

Rollback: restore the DB dump, put the previous backend folder back,
`pm2 reload`, restore the previous web root.

---

## 7. Open issues to keep on radar

These are not deployment blockers but are still present in this code:

1. **“Last moved by” shows the oldest log.** `projects.repository.js`
   `updateTask` takes `latest[0]` from `getTaskLogs`, which orders ascending.
   Query `ORDER BY created_at DESC LIMIT 1`.
2. **Project-linked ticket moves can 403.** `ProjectTaskBoard` moves tickets
   while ticket-module `_assertProjectTaskManager` / `isProjectTeamMember`
   still enforce ticket rules; align project-context authorization.

### Resolved in this build (do not re-add as known issues)

- **Duplicate outbox processing in cluster mode** — `claimUnprocessedOutbox()`
  uses a transaction with `FOR UPDATE SKIP LOCKED`; the claim is committed only
  after fan-out and `processed_at` are written. Safe with `WORKERS > 1`.
- **No native Chrome notification** — `html.Notification(...)` now fires for
  ticket and project/task events that carry `notificationId`. Native click
  marks the notification read and opens `/ticket/{id}` or `/projects`. The
  permission banner requests permission only from a user gesture, and the icon
  is the HTTPS-served `/icons/Icon-192.png`.
- **Rate limiting behind a proxy** — `app.js` sets `app.set('trust proxy', 1)`;
  the proxy must forward `X-Forwarded-For`.
