const pool = require('../../database/db');

class TicketRepository {
  async getTicketDetails(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE root_finder AS (
        -- Find the absolute root of this ticket lineage
        SELECT id, parent_ticket_id FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id FROM tickets t
        JOIN root_finder rf ON t.id = rf.parent_ticket_id
      ),
      the_root AS (
        SELECT id FROM root_finder WHERE parent_ticket_id IS NULL LIMIT 1
      ),
      full_lineage AS (
        -- Get every single ticket in this root's entire tree
        SELECT id, parent_ticket_id, created_by_dept, assigned_dept_id, created_at FROM tickets WHERE id = (SELECT id FROM the_root)
        UNION ALL
        SELECT t.id, t.parent_ticket_id, t.created_by_dept, t.assigned_dept_id, t.created_at FROM tickets t
        JOIN full_lineage fl ON t.parent_ticket_id = fl.id
      ),
      journey_steps AS (
        -- Capture every unique department that has ever touched this project
        SELECT DISTINCT ON (dept_id)
          dept_id as id, code, name, first_seen
        FROM (
          SELECT created_by_dept as dept_id, created_at as first_seen FROM full_lineage
          UNION ALL
          SELECT assigned_dept_id as dept_id, created_at as first_seen FROM full_lineage
        ) raw_steps
        JOIN departments d ON d.id = dept_id
        ORDER BY dept_id, first_seen ASC
      )
      SELECT
        t.id, t.title, t.description, t.status, t.priority,
        t.ticket_number,
        t.assigned_dept_id, t.created_by_dept, t.assigned_to_id,
        t.transferred_from, t.transferred_at,
        t.due_date, t.created_at, t.updated_at,
        t.closed_at, t.reopened_at, t.reopen_count,
        t.is_sub_ticket, t.overall_progress,
        t.parent_ticket_id, t.ticket_type, t.project_id,
        t.archived_at,

        creator.id   AS created_by_id,
        creator.name AS created_by_name,
        cd.code      AS created_by_dept_code,
        cd.name      AS created_by_dept_name,

        ad.id        AS assigned_dept_id,
        ad.code      AS assigned_dept_code,
        ad.name      AS assigned_dept_name,

        assignee.id   AS assigned_to_id,
        assignee.name AS assigned_to_name,
        reporter_assignee.name AS assigned_to_reports_to_name,
        reporter_creator.name AS created_by_reports_to_name,

        ll.action      AS last_action,
        ll.created_at  AS last_updated_at,
        ll.acted_by_name AS last_acted_by_name,

        tf.code AS transferred_from_code,
        pt.title AS parent_ticket_title,
        pt.ticket_number AS parent_ticket_number,
        t.parent_ticket_id, t.ticket_type,

        -- Fetch immediate children count
        (SELECT COUNT(*) FROM tickets WHERE parent_ticket_id = t.id) as immediate_child_count,
        
        -- Check if there are any unfinalized (not closed) descendants
        EXISTS (
          WITH RECURSIVE descendants AS (
            SELECT id, status FROM tickets WHERE parent_ticket_id = t.id
            UNION ALL
            SELECT child.id, child.status FROM tickets child
            JOIN descendants d ON child.parent_ticket_id = d.id
          )
          SELECT 1 FROM descendants WHERE status != 'closed'
        ) as has_active_children,

        -- Flag tickets that were disputed & closed by a manager
        EXISTS (
          SELECT 1 FROM ticket_logs tl WHERE tl.ticket_id = t.id AND tl.action = 'disputed'
        ) AS disputed,

        -- Fetch recursive department journey (Global Project Journey)
        (
          SELECT json_agg(js) FROM (
            SELECT id, code, name,
            CASE 
              WHEN id = (SELECT created_by_dept FROM tickets WHERE id = (SELECT id FROM the_root)) THEN 'ORIGIN'
              WHEN id = t.assigned_dept_id THEN 'CURRENT'
              ELSE 'LINK'
            END as role
            FROM journey_steps 
            ORDER BY first_seen ASC
          ) js
        ) AS dept_journey,

        -- Task members (Trello-style team on the card)
        tm.members AS members

      FROM tickets t
      LEFT JOIN users creator  ON creator.id = t.created_by_id
      LEFT JOIN departments cd ON cd.id = t.created_by_dept
      LEFT JOIN departments ad ON ad.id = t.assigned_dept_id
      LEFT JOIN users assignee ON assignee.id = t.assigned_to_id
      LEFT JOIN users reporter_assignee ON reporter_assignee.id = assignee.reports_to
      LEFT JOIN users reporter_creator ON reporter_creator.id = creator.reports_to
      LEFT JOIN departments tf ON tf.id = t.transferred_from
      LEFT JOIN tickets pt     ON pt.id = t.parent_ticket_id
      LEFT JOIN LATERAL (
        SELECT tl.action, tl.created_at, u.name as acted_by_name, d.name as acted_by_dept_name
        FROM ticket_logs tl
        JOIN users u ON u.id = tl.acted_by_id
        LEFT JOIN departments d ON d.id = u.department_id
        WHERE tl.ticket_id = t.id
        ORDER BY tl.created_at DESC
        LIMIT 1
      ) ll ON TRUE
      LEFT JOIN LATERAL (
        SELECT COALESCE(
          json_agg(
            json_build_object(
              'id', u.id,
              'name', u.name,
              'email', u.email,
              'dept_code', COALESCE(d.code, ''),
              'dept_name', COALESCE(d.name, '')
            )
            ORDER BY u.name ASC
          ),
          '[]'::json
        ) AS members
        FROM ticket_members tm
        JOIN users u ON u.id = tm.user_id
        LEFT JOIN departments d ON d.id = u.department_id
        WHERE tm.ticket_id = t.id
      ) tm ON TRUE
      WHERE t.id = $1
    `, [ticketId]);

    let ticket = result.rows[0] || null;
    if (ticket) {
      // Fetch ALL descendants recursively for this ticket project
      const childrenResult = await pool.query(`
        WITH RECURSIVE descendants AS (
          -- Base: Immediate children
          SELECT id FROM tickets WHERE parent_ticket_id = $1
          UNION ALL
          -- Recursive: Children of children
          SELECT t.id FROM tickets t
          JOIN descendants d ON t.parent_ticket_id = d.id
        )
        SELECT t.id, t.title, t.description, t.status, t.assigned_dept_id, t.assigned_to_id, t.created_by_id,
               t.ticket_number, t.created_at, t.created_by_dept, t.priority,
               d.code as dept_code, d.name as dept_name, u.name as assignee_name,
               creator.name as created_by_name, cd.code as created_by_dept_code, cd.name as created_by_dept_name
        FROM tickets t
        JOIN descendants d_tree ON t.id = d_tree.id
        LEFT JOIN departments d ON d.id = t.assigned_dept_id
        LEFT JOIN users u ON u.id = t.assigned_to_id
        LEFT JOIN users creator ON creator.id = t.created_by_id
        LEFT JOIN departments cd ON cd.id = t.created_by_dept
      `, [ticketId]);
      ticket.children = childrenResult.rows;
    }

    return ticket;
  }

  async isDepartmentUsedInTree(ticketId, departmentId) {
    const result = await pool.query(`
      WITH RECURSIVE root_finder AS (
        -- Find the absolute root of this ticket lineage
        SELECT id, parent_ticket_id FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id FROM tickets t
        JOIN root_finder rf ON t.id = rf.parent_ticket_id
      ),
      the_root AS (
        SELECT id FROM root_finder WHERE parent_ticket_id IS NULL LIMIT 1
      ),
      full_tree AS (
        -- Get every single ticket in this root's entire tree
        SELECT id, assigned_dept_id FROM tickets WHERE id = (SELECT id FROM the_root)
        UNION ALL
        SELECT t.id, t.assigned_dept_id FROM tickets t
        JOIN full_tree ft ON t.parent_ticket_id = ft.id
      )
      SELECT 1 FROM (
        SELECT assigned_dept_id as dept_id FROM full_tree
        UNION
        SELECT department_id as dept_id FROM sub_ticket_departments WHERE ticket_id IN (SELECT id FROM full_tree)
      ) combined
      WHERE dept_id = $2
      LIMIT 1
    `, [ticketId, departmentId]);
    return result.rows.length > 0;
  }

  async hasUnfinalizedSubTickets(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE descendants AS (
        SELECT id, status FROM tickets WHERE parent_ticket_id = $1
        UNION ALL
        SELECT t.id, t.status FROM tickets t
        JOIN descendants d ON t.parent_ticket_id = d.id
      )
      SELECT 1 FROM descendants
      WHERE status != 'closed'
      LIMIT 1
    `, [ticketId]);
    return result.rows.length > 0;
  }

  // ── Shared visibility / filter predicate ─────────────────────────────────
  // Used by both the ticket list and the department insights endpoint so the
  // summary numbers always describe exactly the tickets the user can see.
  _buildVisibilityWhere(user, filters = {}) {
    const {
      status, priority, scope, search,
      departmentId, createdFrom, createdTo, overdueOnly,
    } = filters;
    const params = [];
    let whereClause = 'WHERE t.parent_ticket_id IS NULL AND t.project_id IS NULL';
    const extraCTEs = [];

    if (scope === 'team') {
      // "My Team" = every ticket of the departments where the manager has
      // direct reports OUTSIDE the manager's own department. Tickets handled
      // by people inside the department stay in the normal department view.
      params.push(user.id);
      const userIdParam = `$${params.length}`;
      params.push(user.department_id);
      const deptIdParam = `$${params.length}`;
      extraCTEs.push(`team_report_departments AS (
        SELECT DISTINCT department_id FROM users
        WHERE reports_to = ${userIdParam}
          AND department_id <> ${deptIdParam}
          AND is_active = TRUE
      )`);
      extraCTEs.push(`team_visible_roots AS (
        SELECT t.id FROM tickets t
        WHERE t.parent_ticket_id IS NULL
          AND (
            t.assigned_dept_id IN (SELECT department_id FROM team_report_departments)
            OR t.created_by_dept IN (SELECT department_id FROM team_report_departments)
          )
      )`);
      whereClause += ` AND t.id IN (SELECT id FROM team_visible_roots)`;
    } else if (user.role === 'ceo') {
      // CEO sees all top-level — only company isolation applies (added below)
    } else {
      params.push(user.department_id);
      const deptParam = `$${params.length}`;
      extraCTEs.push(`user_visible_roots AS (
        WITH RECURSIVE walk_up AS (
          SELECT id, parent_ticket_id FROM tickets
          WHERE assigned_dept_id = ${deptParam} OR created_by_dept = ${deptParam}
          UNION ALL
          SELECT t.id, t.parent_ticket_id FROM tickets t
          JOIN walk_up wu ON t.id = wu.parent_ticket_id
        )
        SELECT id FROM walk_up WHERE parent_ticket_id IS NULL
      )`);
      whereClause += ` AND t.id IN (SELECT id FROM user_visible_roots)`;
    }

    // ── Company-level isolation ──────────────────────────────────────────────
    params.push(user.see_all_companies || false);
    params.push(user.company_id);
    const seeAllIdx = `$${params.length - 1}`;
    const companyParam = `$${params.length}`;
    if (user.role === 'ceo') {
      extraCTEs.push(`ceo_company_roots AS (
        WITH RECURSIVE walk_up AS (
          SELECT t.id, t.parent_ticket_id FROM tickets t
          JOIN departments d ON d.id IN (t.assigned_dept_id, t.created_by_dept)
          WHERE d.company_id = ${companyParam}
             OR (d.is_shared = TRUE AND EXISTS (
               SELECT 1 FROM users u WHERE u.id = t.created_by_id AND u.company_id = ${companyParam}
             ))
          UNION ALL
          SELECT t.id, t.parent_ticket_id FROM tickets t
          JOIN walk_up wu ON t.id = wu.parent_ticket_id
        )
        SELECT id FROM walk_up WHERE parent_ticket_id IS NULL
      )`);
      whereClause += ` AND (${seeAllIdx} OR t.id IN (SELECT id FROM ceo_company_roots))`;
    } else {
      extraCTEs.push(`company_visible_roots AS (
        WITH RECURSIVE walk_up AS (
          SELECT t.id, t.parent_ticket_id FROM tickets t
          JOIN departments d ON d.id IN (t.assigned_dept_id, t.created_by_dept)
          WHERE d.company_id = ${companyParam} OR d.is_shared = TRUE
          UNION ALL
          SELECT t.id, t.parent_ticket_id FROM tickets t
          JOIN walk_up wu ON t.id = wu.parent_ticket_id
        )
        SELECT id FROM walk_up WHERE parent_ticket_id IS NULL
      )`);
      whereClause += ` AND (${seeAllIdx} OR t.id IN (SELECT id FROM company_visible_roots))`;
    }

    if (status) {
      params.push(status);
      whereClause += ` AND t.status = $${params.length}`;
    }
    if (priority) {
      params.push(priority);
      whereClause += ` AND t.priority = $${params.length}`;
    }
    if (search) {
      // Match every word separately, so "arsalan khan" still finds a person
      // whose name is stored as "Muhammad Arsalan Khan". Each term can match
      // the ticket itself, its creator/assignee, or its department.
      const terms = String(search)
        .trim()
        .split(/\s+/)
        .filter(Boolean)
        .slice(0, 8);

      for (const term of terms) {
        params.push(`%${term}%`);
        const searchParam = `$${params.length}`;
        whereClause += ` AND (
          t.ticket_number::text ILIKE ${searchParam}
          OR t.title ILIKE ${searchParam}
          OR t.description ILIKE ${searchParam}
          OR EXISTS (
            SELECT 1 FROM users su
            WHERE su.id IN (t.created_by_id, t.assigned_to_id)
              AND (su.name ILIKE ${searchParam} OR su.email ILIKE ${searchParam})
          )
          OR EXISTS (
            SELECT 1 FROM departments sd
            WHERE sd.id IN (t.assigned_dept_id, t.created_by_dept)
              AND (sd.name ILIKE ${searchParam} OR sd.code ILIKE ${searchParam})
          )
        )`;
      }
    }

    // Sender department — "which department sent this ticket?"
    if (departmentId != null && departmentId !== '' && departmentId !== 'all') {
      params.push(Number(departmentId));
      whereClause += ` AND t.created_by_dept = $${params.length}`;
    }
    if (createdFrom) {
      params.push(createdFrom);
      whereClause += ` AND t.created_at >= $${params.length}::date`;
    }
    if (createdTo) {
      params.push(createdTo);
      whereClause += ` AND t.created_at < ($${params.length}::date + 1)`;
    }
    if (overdueOnly === true || overdueOnly === 'true') {
      whereClause += ` AND t.due_date < NOW() AND t.status <> 'closed'`;
    }

    return { whereClause, extraCTEs, params };
  }

  // ── Department insights (summary + per-sender-department breakdown) ───────
  // No role guard in the service: every user gets numbers for the tickets
  // they are allowed to see, using the exact same filter predicate as the list.
  async getTicketInsights(user, filters = {}) {
    const { whereClause, extraCTEs, params } = this._buildVisibilityWhere(user, filters);
    const extraCTESQL = extraCTEs.length ? extraCTEs.join(',\n        ') + ',\n        ' : '';
    const visibleCTE = `
      WITH RECURSIVE
      ${extraCTESQL}visible_tickets AS (
        SELECT t.id, t.status, t.priority, t.created_by_dept, t.assigned_to_id,
               t.created_at, t.due_date, t.closed_at,
               d.id AS sender_dept_id, d.code AS sender_dept_code, d.name AS sender_dept_name
        FROM tickets t
        LEFT JOIN departments d ON d.id = t.created_by_dept
        ${whereClause}
      )`;

    const [summaryRes, deptRes] = await Promise.all([
      pool.query(`${visibleCTE}
        SELECT
          COUNT(*)::int                                                    AS total,
          COUNT(*) FILTER (WHERE status = 'open')::int                    AS open,
          COUNT(*) FILTER (WHERE status = 'in_progress')::int             AS in_progress,
          COUNT(*) FILTER (WHERE status = 'closed')::int                  AS closed,
          COUNT(*) FILTER (WHERE priority = 'urgent')::int                AS urgent,
          COUNT(*) FILTER (WHERE priority = 'high')::int                  AS high_priority,
          COUNT(*) FILTER (WHERE assigned_to_id IS NULL)::int             AS unassigned,
          COUNT(*) FILTER (WHERE due_date < NOW() AND status <> 'closed')::int AS overdue,
          COUNT(DISTINCT sender_dept_id)::int                             AS department_count
        FROM visible_tickets`, params),
      pool.query(`${visibleCTE}
        SELECT
          sender_dept_id   AS id,
          sender_dept_code AS code,
          sender_dept_name AS name,
          COUNT(*)::int                                        AS total,
          COUNT(*) FILTER (WHERE status = 'open')::int         AS open,
          COUNT(*) FILTER (WHERE status = 'in_progress')::int  AS in_progress,
          COUNT(*) FILTER (WHERE status = 'closed')::int       AS closed,
          COUNT(*) FILTER (WHERE priority = 'urgent')::int     AS urgent,
          COUNT(*) FILTER (WHERE due_date < NOW() AND status <> 'closed')::int AS overdue
        FROM visible_tickets
        WHERE sender_dept_id IS NOT NULL
        GROUP BY sender_dept_id, sender_dept_code, sender_dept_name
        ORDER BY total DESC, name ASC
        LIMIT 8`, params),
    ]);

    const s = summaryRes.rows[0] || {};
    const num = (v) => Number(v || 0);
    return {
      total: num(s.total),
      open: num(s.open),
      in_progress: num(s.in_progress),
      closed: num(s.closed),
      urgent: num(s.urgent),
      high_priority: num(s.high_priority),
      unassigned: num(s.unassigned),
      overdue: num(s.overdue),
      department_count: num(s.department_count),
      by_department: deptRes.rows.map((r) => ({
        id: num(r.id),
        code: r.code || '',
        name: r.name || 'Unknown department',
        total: num(r.total),
        open: num(r.open),
        in_progress: num(r.in_progress),
        closed: num(r.closed),
        urgent: num(r.urgent),
        overdue: num(r.overdue),
      })),
    };
  }

  // ── Get tickets visible to this user based on role ────────────────────────
  async getVisibleTickets(user, filters = {}) {
    const { page = 1, limit = 15, search, cursor, cursorId } = filters;
    const effectiveLimit = search ? 100 : Number(limit);
    const offset = (Number(page) - 1) * effectiveLimit;
    const useCursor = cursor && cursorId;

    const { whereClause, extraCTEs, params } = this._buildVisibilityWhere(user, filters);

    if (useCursor) {
      params.push(cursor, cursorId);
      const cursorIdx = params.length;
      whereClause += ` AND (ll.created_at, t.id) < ($${cursorIdx - 1}::timestamptz, $${cursorIdx})`;
    }

    params.push(effectiveLimit, offset);

    const extraCTESQL = extraCTEs.length ? extraCTEs.join(',\n        ') + ',\n        ' : '';
    const query = `
      WITH RECURSIVE
      ${extraCTESQL}root_finder AS (
        -- For each ticket in the list, find its absolute root
        SELECT id as leaf_id, id, parent_ticket_id FROM tickets t
        UNION ALL
        SELECT rf.leaf_id, t.id, t.parent_ticket_id FROM tickets t
        JOIN root_finder rf ON t.id = rf.parent_ticket_id
      ),
      the_roots AS (
        SELECT leaf_id, id as root_id FROM root_finder WHERE parent_ticket_id IS NULL
      ),
      tree_lineage AS (
        -- Get every single ticket in every relevant root's tree
        SELECT tr.leaf_id, t.id, t.parent_ticket_id, t.created_by_dept, t.assigned_dept_id, t.created_at 
        FROM tickets t
        JOIN the_roots tr ON t.id = tr.root_id
        UNION ALL
        SELECT tl.leaf_id, t.id, t.parent_ticket_id, t.created_by_dept, t.assigned_dept_id, t.created_at 
        FROM tickets t
        JOIN tree_lineage tl ON t.parent_ticket_id = tl.id
      ),
      journey_agg AS (
        -- Aggregate unique departments per project tree
        SELECT leaf_id, json_agg(js ORDER BY first_seen ASC) as journey FROM (
          SELECT DISTINCT ON (tl.leaf_id, d.id)
            tl.leaf_id, d.id as id, d.code, d.name, MIN(tl.created_at) as first_seen,
            CASE 
              WHEN d.id = (SELECT created_by_dept FROM tickets WHERE id = (SELECT root_id FROM the_roots WHERE leaf_id = tl.leaf_id)) THEN 'ORIGIN'
              ELSE 'LINK'
            END as role
          FROM tree_lineage tl
          JOIN departments d ON (d.id = tl.created_by_dept OR d.id = tl.assigned_dept_id)
          GROUP BY tl.leaf_id, d.id, d.code, d.name
        ) js
        GROUP BY leaf_id
      )
      SELECT
        COUNT(*) OVER() AS total_count,
        t.id, t.title, t.description, t.status, t.priority,
        t.ticket_number,
        t.assigned_dept_id, t.created_by_dept, t.assigned_to_id,
        t.transferred_from, t.transferred_at,
        t.due_date, t.created_at, t.updated_at,
        t.reopen_count, t.closed_at,
        t.is_sub_ticket, t.overall_progress,

        creator.id   AS created_by_id,
        creator.name AS created_by_name,
        cd.code      AS created_by_dept_code,
        cd.name      AS created_by_dept_name,

        ad.id        AS assigned_dept_id,
        ad.code      AS assigned_dept_code,
        ad.name      AS assigned_dept_name,

        assignee.id   AS assigned_to_id,
        assignee.name AS assigned_to_name,

        ll.action      AS last_action,
        ll.created_at  AS last_updated_at,
        ll.acted_by_name AS last_acted_by_name,

        tf.code AS transferred_from_code,
        pt.title AS parent_ticket_title,
        pt.ticket_number AS parent_ticket_number,
        t.parent_ticket_id, t.ticket_type,

        -- Fetch children count
        (SELECT COUNT(*) FROM tickets WHERE parent_ticket_id = t.id) as immediate_child_count,

        -- Check if there are any unfinalized (not closed) descendants
        EXISTS (
          WITH RECURSIVE descendants AS (
            SELECT id, status FROM tickets WHERE parent_ticket_id = t.id
            UNION ALL
            SELECT child.id, child.status FROM tickets child
            JOIN descendants d ON child.parent_ticket_id = d.id
          )
          SELECT 1 FROM descendants WHERE status != 'closed'
        ) as has_active_children,

        -- Flag tickets that were disputed & closed by a manager
        EXISTS (
          SELECT 1 FROM ticket_logs tl WHERE tl.ticket_id = t.id AND tl.action = 'disputed'
        ) AS disputed,

        -- Fetch Global Project Journey
        COALESCE(ja.journey, '[]'::json) as dept_journey

      FROM tickets t
      LEFT JOIN users       creator  ON creator.id  = t.created_by_id
      LEFT JOIN departments cd       ON cd.id        = t.created_by_dept
      LEFT JOIN departments ad       ON ad.id        = t.assigned_dept_id
      LEFT JOIN users  assignee ON assignee.id  = t.assigned_to_id
      LEFT JOIN users  reporter_assignee ON reporter_assignee.id = assignee.reports_to
      LEFT JOIN users  reporter_creator ON reporter_creator.id = creator.reports_to
      LEFT JOIN departments tf  ON tf.id        = t.transferred_from
      LEFT JOIN tickets pt     ON pt.id        = t.parent_ticket_id
      LEFT JOIN journey_agg ja ON ja.leaf_id   = t.id
      LEFT JOIN LATERAL (
        SELECT tl.action, tl.created_at, u.name as acted_by_name, d.name as acted_by_dept_name
        FROM ticket_logs tl
        JOIN users u ON u.id = tl.acted_by_id
        LEFT JOIN departments d ON d.id = u.department_id
        WHERE tl.ticket_id = t.id
        ORDER BY tl.created_at DESC
        LIMIT 1
      ) ll ON TRUE
      ${whereClause}
      ORDER BY
        ll.created_at DESC NULLS LAST,
        CASE t.priority WHEN 'urgent' THEN 1 WHEN 'high' THEN 2 WHEN 'medium' THEN 3 ELSE 4 END
      LIMIT $${params.length - 1} OFFSET $${params.length}
    `;

    const result = await pool.query(query, params);
    const total = result.rows.length > 0 ? Number(result.rows[0].total_count) : 0;
    const tickets = await this.enrichTicketsWithChildData(result.rows, user);
    // Return the limit actually used so the controller can compute totalPages
    // from the same value. (Search requests are widened to 100 above.)
    return { tickets, total, limit: effectiveLimit };
  }

  async _getAssignableDepartmentIds(user) {
    if (!user) return new Set();
    const result = await pool.query(
      `SELECT DISTINCT department_id FROM users
       WHERE reports_to = $1 AND department_id <> $2 AND is_active = TRUE`,
      [user.id, user.department_id]
    );
    return new Set(result.rows.map((r) => Number(r.department_id)));
  }

  _canAssignInDepartment(deptId, user, assignableDepts) {
    if (!user) return false;
    if (user.role === 'ceo') return true;
    const dept = Number(deptId);
    if (Number.isFinite(dept) && dept === Number(user.department_id)) return true;
    return assignableDepts.has(dept);
  }

  async enrichTicketsWithChildData(tickets, user = null) {
    if (tickets.length === 0) return tickets;
    const ids = tickets.map(t => t.id);
    const assignableDepts = await this._getAssignableDepartmentIds(user);
    const canAssign = (deptId) =>
      this._canAssignInDepartment(deptId, user, assignableDepts);

    // Fetch ALL descendants for these master tickets recursively
    const children = await pool.query(`
      WITH RECURSIVE descendants AS (
        -- Base: Immediate children of the master tickets
        SELECT id, parent_ticket_id, id as top_level_parent_id 
        FROM tickets 
        WHERE parent_ticket_id = ANY($1::int[])
        
        UNION ALL
        
        -- Recursive: Children of the children
        SELECT t.id, t.parent_ticket_id, d.top_level_parent_id
        FROM tickets t
        JOIN descendants d ON t.parent_ticket_id = d.id
      )
      SELECT t.id, t.parent_ticket_id, t.title, t.description, t.status, t.assigned_dept_id, t.assigned_to_id, t.created_by_id,
             d_info.code as dept_code, u.name as assignee_name,
             (SELECT COUNT(*) FROM tickets WHERE parent_ticket_id = t.id) as immediate_child_count,
             EXISTS (
               WITH RECURSIVE sub_descendants AS (
                 SELECT id, status FROM tickets WHERE parent_ticket_id = t.id
                 UNION ALL
                 SELECT child.id, child.status FROM tickets child
                 JOIN sub_descendants sd ON child.parent_ticket_id = sd.id
               )
               SELECT 1 FROM sub_descendants WHERE status != 'closed'
             ) as has_active_children,
             -- We need to know which master ticket this descendant ultimately belongs to
             (
               WITH RECURSIVE root_finder AS (
                 SELECT id, parent_ticket_id FROM tickets WHERE id = t.id
                 UNION ALL
                 SELECT t2.id, t2.parent_ticket_id FROM tickets t2
                 JOIN root_finder rf ON t2.id = rf.parent_ticket_id
               )
               SELECT id FROM root_finder WHERE parent_ticket_id IS NULL LIMIT 1
             ) as master_id
      FROM tickets t
      JOIN descendants desc_tree ON t.id = desc_tree.id
      LEFT JOIN departments d_info ON d_info.id = t.assigned_dept_id
      LEFT JOIN users u ON u.id = t.assigned_to_id
    `, [ids]);

    const byMaster = {};
    for (const child of children.rows) {
      if (!byMaster[child.master_id]) byMaster[child.master_id] = [];
      byMaster[child.master_id].push(child);
    }

    return tickets.map(t => ({
      ...t,
      can_assign: canAssign(t.assigned_dept_id),
      children: (byMaster[t.id] || []).map(child => ({
        ...child,
        can_assign: canAssign(child.assigned_dept_id),
      })),
    }));
  }

  // ── Get tickets assigned to a specific user ──────────────────────────────
  async getMyTickets(userId, filters = {}) {
    const { status, priority, page = 1, limit = 20 } = filters;
    const offset = (Number(page) - 1) * Number(limit);
    const params = [userId];

    // Show top-level tickets where the user is assigned to the ticket itself OR any of its nested children
    let whereClause = `WHERE t.parent_ticket_id IS NULL AND t.project_id IS NULL AND (
      t.assigned_to_id = $1 
      OR EXISTS (
        WITH RECURSIVE child_search AS (
          SELECT id, parent_ticket_id, assigned_to_id FROM tickets WHERE parent_ticket_id = t.id
          UNION ALL
          SELECT child.id, child.parent_ticket_id, child.assigned_to_id FROM tickets child
          JOIN child_search cs ON child.parent_ticket_id = cs.id
        )
        SELECT 1 FROM child_search WHERE assigned_to_id = $1
      )
    )`;

    if (status) {
      params.push(status);
      whereClause += ` AND t.status = $${params.length}`;
    }
    if (priority) {
      params.push(priority);
      whereClause += ` AND t.priority = $${params.length}`;
    }

    params.push(Number(limit), offset);

    const query = `
      WITH RECURSIVE root_finder AS (
        -- For each ticket in the list, find its absolute root
        SELECT id as leaf_id, id, parent_ticket_id FROM tickets t
        UNION ALL
        SELECT rf.leaf_id, t.id, t.parent_ticket_id FROM tickets t
        JOIN root_finder rf ON t.id = rf.parent_ticket_id
      ),
      the_roots AS (
        SELECT leaf_id, id as root_id FROM root_finder WHERE parent_ticket_id IS NULL
      ),
      tree_lineage AS (
        -- Get every single ticket in every relevant root's tree
        SELECT tr.leaf_id, t.id, t.parent_ticket_id, t.created_by_dept, t.assigned_dept_id, t.created_at 
        FROM tickets t
        JOIN the_roots tr ON t.id = tr.root_id
        UNION ALL
        SELECT tl.leaf_id, t.id, t.parent_ticket_id, t.created_by_dept, t.assigned_dept_id, t.created_at 
        FROM tickets t
        JOIN tree_lineage tl ON t.parent_ticket_id = tl.id
      ),
      journey_agg AS (
        -- Aggregate unique departments per project tree
        SELECT leaf_id, json_agg(js ORDER BY first_seen ASC) as journey FROM (
          SELECT DISTINCT ON (tl.leaf_id, d.id)
            tl.leaf_id, d.id as id, d.code, d.name, MIN(tl.created_at) as first_seen,
            CASE 
              WHEN d.id = (SELECT created_by_dept FROM tickets WHERE id = (SELECT root_id FROM the_roots WHERE leaf_id = tl.leaf_id)) THEN 'ORIGIN'
              ELSE 'LINK'
            END as role
          FROM tree_lineage tl
          JOIN departments d ON (d.id = tl.created_by_dept OR d.id = tl.assigned_dept_id)
          GROUP BY tl.leaf_id, d.id, d.code, d.name
        ) js
        GROUP BY leaf_id
      )
      SELECT
        t.id, t.title, t.description, t.status, t.priority,
        t.ticket_number,
        t.assigned_dept_id, t.created_by_dept, t.assigned_to_id,
        t.transferred_from, t.transferred_at,
        t.due_date, t.created_at, t.updated_at,
        t.reopen_count, t.closed_at,
        t.is_sub_ticket, t.overall_progress,

        creator.id   AS created_by_id,
        creator.name AS created_by_name,
        cd.name      AS created_by_dept_name,
        ad.name      AS assigned_dept_name,
        assignee.name AS assigned_to_name,
        reporter_assignee.name AS assigned_to_reports_to_name,
        reporter_creator.name AS created_by_reports_to_name,
        tf.code AS transferred_from_code,
        pt.title AS parent_ticket_title,
        pt.ticket_number AS parent_ticket_number,
        t.parent_ticket_id, t.ticket_type,

        -- Fetch children count
        (SELECT COUNT(*) FROM tickets WHERE parent_ticket_id = t.id) as immediate_child_count,

        -- Fetch Global Project Journey
        COALESCE(ja.journey, '[]'::json) as dept_journey,

        ll.action      AS last_action,
        ll.created_at  AS last_updated_at,
        ll.acted_by_name AS last_acted_by_name
      FROM tickets t
      LEFT JOIN users       creator  ON creator.id  = t.created_by_id
      LEFT JOIN departments cd       ON cd.id        = t.created_by_dept
      LEFT JOIN departments ad       ON ad.id        = t.assigned_dept_id
      LEFT JOIN users  assignee ON assignee.id  = t.assigned_to_id
      LEFT JOIN users  reporter_assignee ON reporter_assignee.id = assignee.reports_to
      LEFT JOIN users  reporter_creator ON reporter_creator.id = creator.reports_to
      LEFT JOIN departments tf  ON tf.id        = t.transferred_from
      LEFT JOIN tickets pt     ON pt.id        = t.parent_ticket_id
      LEFT JOIN journey_agg ja ON ja.leaf_id   = t.id
      LEFT JOIN LATERAL (
        SELECT tl.action, tl.created_at, u.name as acted_by_name
        FROM ticket_logs tl
        JOIN users u ON u.id = tl.acted_by_id
        WHERE tl.ticket_id = t.id
        ORDER BY tl.created_at DESC
        LIMIT 1
      ) ll ON TRUE
      ${whereClause}
      ORDER BY t.created_at DESC
      LIMIT $${params.length - 1} OFFSET $${params.length}
    `;

    const result = await pool.query(query, params);
    return await this.enrichTicketsWithChildData(result.rows);
  }

  // ── Dashboard stats for a user ────────────────────────────────────────────
  async getDashboardStats(user) {
    let whereClause = '';
    const params = [];

    if (user.role !== 'ceo') {
      params.push(user.department_id);
      whereClause = `WHERE (
        assigned_dept_id = $1
        OR created_by_dept = $1
        OR EXISTS (
          WITH RECURSIVE child_search AS (
            SELECT id, assigned_dept_id, created_by_dept FROM tickets WHERE parent_ticket_id = task.id
            UNION ALL
            SELECT child.id, child.assigned_dept_id, child.created_by_dept FROM tickets child
            JOIN child_search cs ON child.parent_ticket_id = cs.id
          )
          SELECT 1 FROM child_search
          WHERE assigned_dept_id = $1 OR created_by_dept = $1
        )
      )`;
    }

    // Company-level isolation (applies to all users, including CEO)
    params.push(user.see_all_companies || false);
    params.push(user.company_id);
    const seeAllIdx = `$${params.length - 1}`;
    const companyIdx = `$${params.length}`;
    if (whereClause === '') {
      // CEO path: only own-company or shared-dept tickets created by own employees
      whereClause = `WHERE (${seeAllIdx} OR EXISTS (
        SELECT 1 FROM departments d
        WHERE d.id IN (task.assigned_dept_id, task.created_by_dept)
        AND (
          d.company_id = ${companyIdx}
          OR (d.is_shared = TRUE AND EXISTS (
            SELECT 1 FROM users u WHERE u.id = task.created_by_id AND u.company_id = ${companyIdx}
          ))
        )
      ) OR EXISTS (
        WITH RECURSIVE sub_dept_search AS (
          SELECT id, assigned_dept_id, created_by_dept FROM tickets WHERE parent_ticket_id = task.id
          UNION ALL
          SELECT child.id, child.assigned_dept_id, child.created_by_dept FROM tickets child
          JOIN sub_dept_search sds ON child.parent_ticket_id = sds.id
        )
        SELECT 1 FROM sub_dept_search sds
        JOIN departments d ON d.id IN (sds.assigned_dept_id, sds.created_by_dept)
        WHERE d.company_id = ${companyIdx}
          OR (d.is_shared = TRUE AND EXISTS (
            SELECT 1 FROM users u WHERE u.id = task.created_by_id AND u.company_id = ${companyIdx}
          ))
      ))`;
    } else {
      // Non-CEO: own-company departments OR any shared department
      whereClause += ` AND (${seeAllIdx} OR EXISTS (
        SELECT 1 FROM departments d
        WHERE d.id IN (task.assigned_dept_id, task.created_by_dept)
        AND (d.company_id = ${companyIdx} OR d.is_shared = TRUE)
      ) OR EXISTS (
        WITH RECURSIVE sub_dept_search AS (
          SELECT id, assigned_dept_id, created_by_dept FROM tickets WHERE parent_ticket_id = task.id
          UNION ALL
          SELECT child.id, child.assigned_dept_id, child.created_by_dept FROM tickets child
          JOIN sub_dept_search sds ON child.parent_ticket_id = sds.id
        )
        SELECT 1 FROM sub_dept_search sds
        JOIN departments d ON d.id IN (sds.assigned_dept_id, sds.created_by_dept)
        WHERE d.company_id = ${companyIdx} OR d.is_shared = TRUE
      ))`;
    }

    // Only count top-level tickets (matches what the ticket list shows)
    const parentNullClause = whereClause === '' ? 'WHERE task.parent_ticket_id IS NULL AND task.project_id IS NULL' : ' AND task.parent_ticket_id IS NULL AND task.project_id IS NULL';
    const result = await pool.query(`
      SELECT
        COUNT(*)                                          AS total,
        COUNT(*) FILTER (WHERE status = 'open')          AS open,
        COUNT(*) FILTER (WHERE status = 'in_progress')   AS in_progress,

        COUNT(*) FILTER (WHERE status = 'closed')        AS closed,
        COUNT(*) FILTER (WHERE priority = 'urgent')      AS urgent,
        COUNT(*) FILTER (WHERE priority = 'high')        AS high_priority,
        COUNT(*) FILTER (WHERE due_date < NOW() AND status NOT IN ('closed')) AS overdue
      FROM tickets task ${whereClause}${parentNullClause}
    `, params);

    return result.rows[0];
  }

  // ── Get single ticket (with permission check) ─────────────────────────────
  async getTicketById(ticketId, user, isSystemUpdate = false) {
    let ticket = await this.getTicketDetails(ticketId);

    if (!ticket) return null;

    ticket = await this.enrichTicketWithSubData(ticket);

    // Same assignment right the ticket list exposes to the UI.
    const detailAssignableDepts = await this._getAssignableDepartmentIds(user);
    ticket.can_assign = this._canAssignInDepartment(
      ticket.assigned_dept_id,
      user,
      detailAssignableDepts
    );

    // ── Fetch comments ─────────────────────────────────────────────
    const commentsRes = await pool.query(`
      SELECT tc.*, u.name AS user_name, d.code AS dept_code
      FROM ticket_comments tc
      JOIN users u       ON u.id = tc.user_id
      JOIN departments d ON d.id = u.department_id
      WHERE tc.ticket_id = $1
      ORDER BY tc.created_at DESC
    `, [ticketId]);
    ticket.comments = commentsRes.rows;

    if (isSystemUpdate) {
      return ticket;
    }

    // ── Project tasks (Trello board): every project team member has full
    // read access. The ticket-workflow visibility chain below does not apply
    // to tasks living inside a project.
    if (ticket.project_id) {
      const isProjectMember = await this.isProjectTeamMember(ticket.project_id, user.id);
      if (isProjectMember) return ticket;
    }

    // CEO: company-level check instead of department-level
    if (user.role === 'ceo') {
      if (!user.see_all_companies) {
        // CEO: only own-company tickets OR shared-dept tickets created by own employees
        const ceoCompanyCheck = await pool.query(
          `SELECT 1 FROM departments d
           WHERE d.id IN ($2, $3)
           AND (
             d.company_id = $1
             OR (d.is_shared = TRUE AND EXISTS (
               SELECT 1 FROM users u WHERE u.id = $4 AND u.company_id = $1
             ))
           )
           LIMIT 1`,
          [user.company_id, ticket.assigned_dept_id, ticket.created_by_dept, ticket.created_by_id]
        );
        if (ceoCompanyCheck.rows.length === 0) {
          // Also check sub-ticket departments
          const subCheck = await pool.query(
            `WITH RECURSIVE sub_dept_search AS (
               SELECT id, assigned_dept_id, created_by_dept FROM tickets WHERE parent_ticket_id = $1
               UNION ALL
               SELECT child.id, child.assigned_dept_id, child.created_by_dept FROM tickets child
               JOIN sub_dept_search sds ON child.parent_ticket_id = sds.id
             )
             SELECT 1 FROM sub_dept_search sds
             JOIN departments d ON d.id IN (sds.assigned_dept_id, sds.created_by_dept)
             WHERE d.company_id = $2 OR (d.is_shared = TRUE AND EXISTS (
               SELECT 1 FROM users u WHERE u.id = $3 AND u.company_id = $2
             ))
             LIMIT 1`,
            [ticket.id, user.company_id, ticket.created_by_id]
          );
          if (subCheck.rows.length === 0) {
            return { forbidden: true };
          }
        }
      }
      return ticket;
    }

    const isCreatorDept = Number(ticket.created_by_dept) === Number(user.department_id);
    const isAssignedDept = Number(ticket.assigned_dept_id) === Number(user.department_id);
    const isTransferrer = Number(ticket.transferred_from) === Number(user.department_id);
    const isResolver = ticket.assigned_to_id === user.id;

    // Company-level check: ticket's department must belong to user's company or be shared
    let sameCompany = user.see_all_companies;
    if (!sameCompany) {
      const directCheck = await pool.query(
        `SELECT 1 FROM departments d
         WHERE d.id IN ($1, $2)
         AND (d.company_id = $3 OR d.is_shared = TRUE)
         LIMIT 1`,
        [ticket.assigned_dept_id, ticket.created_by_dept, user.company_id]
      );
      sameCompany = directCheck.rows.length > 0;
      if (!sameCompany) {
        const subCheck = await pool.query(
          `WITH RECURSIVE sub_dept_search AS (
             SELECT id, assigned_dept_id, created_by_dept FROM tickets WHERE parent_ticket_id = $1
             UNION ALL
             SELECT child.id, child.assigned_dept_id, child.created_by_dept FROM tickets child
             JOIN sub_dept_search sds ON child.parent_ticket_id = sds.id
           )
           SELECT 1 FROM sub_dept_search sds
           JOIN departments d ON d.id IN (sds.assigned_dept_id, sds.created_by_dept)
           WHERE d.company_id = $2 OR d.is_shared = TRUE
           LIMIT 1`,
          [ticket.id, user.company_id]
        );
        sameCompany = subCheck.rows.length > 0;
      }
    }

    let isSubTicketDept = false;
    if (ticket.is_sub_ticket) {
      const subDeptCheck = await pool.query(
        `SELECT 1 FROM sub_ticket_departments WHERE ticket_id = $1 AND department_id = $2 LIMIT 1`,
        [ticketId, user.department_id]
      );
      isSubTicketDept = subDeptCheck.rows.length > 0;
    }

    if (!sameCompany) {
      return { forbidden: true };
    }

    if (!isAssignedDept && !isCreatorDept && !isTransferrer && !isResolver && !isSubTicketDept) {
      // Check if user's department is anywhere in the project tree's journey
      // (covers: any descendant's creator/assignee dept, transferred depts, etc.)
      if (Array.isArray(ticket.dept_journey) && ticket.dept_journey.some(
        step => Number(step.id) === Number(user.department_id)
      )) {
        return ticket;
      }
      // Check if ticket's creator or assignee is a direct report of the user
      // (supports the "My Team" view — manager can see reports' tickets)
      if (ticket.created_by_id) {
        const reportsToMe = await pool.query(
          `SELECT 1 FROM users WHERE id = $1 AND reports_to = $2 LIMIT 1`,
          [ticket.created_by_id, user.id]
        );
        if (reportsToMe.rows.length > 0) return ticket;
      }
      if (ticket.assigned_to_id && Number(ticket.assigned_to_id) !== Number(ticket.created_by_id)) {
        const reportsToMe = await pool.query(
          `SELECT 1 FROM users WHERE id = $1 AND reports_to = $2 LIMIT 1`,
          [ticket.assigned_to_id, user.id]
        );
        if (reportsToMe.rows.length > 0) return ticket;
      }
      // My Team also covers every ticket of a department where the manager
      // has a direct report (not only tickets that report personally handled).
      const reportDeptCheck = await pool.query(
        `SELECT 1 FROM users
         WHERE reports_to = $1
           AND department_id IN ($2, $3)
           AND is_active = TRUE
         LIMIT 1`,
        [user.id, ticket.assigned_dept_id, ticket.created_by_dept]
      );
      if (reportDeptCheck.rows.length > 0) return ticket;
      // For sub-tickets, walk up the parent chain via single recursive CTE
      if (ticket.parent_ticket_id) {
        const chainResult = await pool.query(`
          WITH RECURSIVE parent_chain AS (
            SELECT id, parent_ticket_id, created_by_dept, assigned_dept_id, transferred_from, assigned_to_id
            FROM tickets WHERE id = $1
            UNION ALL
            SELECT t.id, t.parent_ticket_id, t.created_by_dept, t.assigned_dept_id, t.transferred_from, t.assigned_to_id
            FROM tickets t
            JOIN parent_chain pc ON t.id = pc.parent_ticket_id
          )
          SELECT 1 FROM parent_chain
          WHERE id != $1
            AND (created_by_dept = $2 OR assigned_dept_id = $2 OR transferred_from = $2 OR assigned_to_id = $3)
          LIMIT 1
        `, [ticket.id, user.department_id, user.id]);
        if (chainResult.rows.length > 0) return ticket;
      }
      return { forbidden: true };
    }

    return ticket;
  }

  // ── Create ticket ─────────────────────────────────────────────────────────
  async createTicket({ title, description, priority, assignedDeptId, dueDate, createdBy, assignedToId, parentTicketId = null, ticketType = 'standard', projectId = null, status: requestedStatus = null, _outboxClient = null }) {
    const ownClient = !_outboxClient;
    const client = _outboxClient || await pool.connect();
    try {
      if (ownClient) await client.query('BEGIN');

      if (projectId != null) {
        const projRes = await client.query(`SELECT id FROM projects WHERE id = $1`, [projectId]);
        if (projRes.rows.length === 0) {
          throw { statusCode: 400, message: 'Project not found' };
        }
      }

      // All tickets start as open regardless of assignment
      let status = 'open';
      const isSubTicket = parentTicketId != null;

      // Tickets created for a project must only live inside that project.
      // When a sub-ticket is created under a project ticket and no explicit
      // projectId was passed, inherit the parent ticket's project so the
      // sub-ticket cannot leak out to another project (or to the board).
      let effectiveProjectId = null;
      if (projectId != null) {
        effectiveProjectId = Number(projectId);
      } else if (parentTicketId != null) {
        const parentProjRes = await client.query(
          `SELECT project_id FROM tickets WHERE id = $1`,
          [parentTicketId]
        );
        const parentProjectId = parentProjRes.rows[0]?.project_id;
        if (parentProjectId != null) effectiveProjectId = parentProjectId;
      }

      // Trello board: a project task can be dropped straight into any list
      // at creation time (To Do / In Progress / Done).
      if (
        effectiveProjectId != null &&
        ['open', 'in_progress', 'closed'].includes(requestedStatus)
      ) {
        status = requestedStatus;
      }

      // Generate ticket number
      let ticketNumber;
      if (parentTicketId) {
        const parentRes = await client.query(`SELECT ticket_number FROM tickets WHERE id = $1`, [parentTicketId]);
        const parentNumber = parentRes.rows[0]?.ticket_number;
        if (parentNumber) {
          const subCountRes = await client.query(`SELECT COUNT(*) AS cnt FROM tickets WHERE parent_ticket_id = $1`, [parentTicketId]);
          const subSerial = (subCountRes.rows[0]?.cnt || 0) + 1;
          ticketNumber = `${parentNumber}-SUB-${String(subSerial).padStart(3, '0')}`;
        }
      }
      if (!ticketNumber) {
        if (effectiveProjectId != null) {
          // Project tasks live in their own global series: UMP-TA-000…
          const seqRes = await client.query(`SELECT NEXTVAL('task_number_seq') AS val`);
          ticketNumber = `UMP-TA-${String(seqRes.rows[0].val).padStart(3, '0')}`;
        } else {
          const seqRes = await client.query(`SELECT NEXTVAL('ticket_number_seq') AS val`);
          const seqVal = seqRes.rows[0].val;
          ticketNumber = `UMP-TKQ-${String(seqVal).padStart(3, '0')}`;
        }
      }

      const result = await client.query(`
        INSERT INTO tickets
          (title, description, priority, assigned_dept_id, due_date, created_by_id, created_by_dept, assigned_to_id, status, parent_ticket_id, ticket_type, is_sub_ticket, ticket_number, version, project_id)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, 1, $14)
        RETURNING id
      `, [title, description, priority, assignedDeptId, dueDate || null, createdBy.id, createdBy.department_id, assignedToId || null, status, parentTicketId, ticketType, isSubTicket, ticketNumber, effectiveProjectId || null]);

      const ticketId = result.rows[0].id;

      const detailRes = await client.query(`
        SELECT t.id, t.title, t.description, t.status, t.priority,
               t.ticket_number, t.assigned_dept_id, t.created_by_dept, t.assigned_to_id,
               t.due_date, t.created_at, t.updated_at, t.is_sub_ticket, t.overall_progress,
               t.parent_ticket_id, t.ticket_type, t.version, t.created_by_id, t.project_id,
               ad.name AS assigned_dept_name, cd.name AS created_by_dept_name,
               u.name AS assigned_to_name
        FROM tickets t
        LEFT JOIN departments ad ON ad.id = t.assigned_dept_id
        LEFT JOIN departments cd ON cd.id = t.created_by_dept
        LEFT JOIN users u ON u.id = t.assigned_to_id
        WHERE t.id = $1
      `, [ticketId]);
      const ticket = detailRes.rows[0] || null;

      if (ticket) {
        await this.insertOutbox({
          eventType: 'TICKET_CREATED',
          ticketId,
          parentTicketId: ticket.parent_ticket_id || null,
          payload: { ticket },
          version: ticket.version || 1,
          actingUserId: createdBy.id,
        }, client);
      }

      if (ownClient) await client.query('COMMIT');
      return ticket;
    } catch (err) {
      if (ownClient) {
        try { await client.query('ROLLBACK'); } catch (_) {}
      }
      throw err;
    } finally {
      if (ownClient) client.release();
    }
  }

  // ── Update ticket status ─────────────────────────────────────────────────
  async updateStatus(ticketId, status, user) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      await client.query(`
        UPDATE tickets SET
          status = $1::VARCHAR,
          closed_by_id = CASE WHEN $1::VARCHAR = 'closed' THEN $2 ELSE closed_by_id END,
          closed_at    = CASE WHEN $1::VARCHAR = 'closed' THEN NOW() ELSE closed_at END,
          version = COALESCE(version, 0) + 1
        WHERE id = $3
      `, [status, user.id, ticketId]);

      const row = await client.query(`SELECT * FROM tickets WHERE id = $1`, [ticketId]);
      const ticket = row.rows[0];
      if (ticket) {
        await this.insertOutbox({
          eventType: 'TICKET_STATUS_UPDATED',
          ticketId,
          parentTicketId: ticket.parent_ticket_id,
          payload: { ticket },
          version: ticket.version || 1,
          actingUserId: user.id,
        }, client);
      }
      await client.query('COMMIT');
      return ticket || null;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Update generic ticket fields ──────────────────────────────────────────
  async updateTicketField(ticketId, userId, fields) {
    const allowed = ['title', 'description', 'priority', 'due_date', 'dueDate'];
    const sets = [];
    const params = [];
    let idx = 1;

    for (const [key, value] of Object.entries(fields)) {
      if (allowed.includes(key)) {
        const col = key === 'dueDate' || key === 'due_date' ? 'due_date' : key;
        sets.push(`${col} = $${idx++}`);
        params.push(value);
      }
    }

    if (sets.length === 0) return null;

    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      sets.push(`version = COALESCE(version, 0) + 1`);
      params.push(ticketId);
      await client.query(`
        UPDATE tickets SET ${sets.join(', ')}, updated_at = NOW()
        WHERE id = $${idx}
      `, params);

      const row = await client.query(`SELECT * FROM tickets WHERE id = $1`, [ticketId]);
      const ticket = row.rows[0];
      if (ticket) {
        await this.insertOutbox({
          eventType: 'TICKET_UPDATED',
          ticketId,
          parentTicketId: ticket.parent_ticket_id,
          payload: { ticket, changedFields: Object.keys(fields) },
          version: ticket.version || 1,
          actingUserId: userId,
        }, client);
      }
      await client.query('COMMIT');
      return ticket || null;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Task members (Trello-style team on a task) ───────────────────────────
  async getTicketMembers(ticketId) {
    const result = await pool.query(`
      SELECT tm.user_id AS id, u.name, u.email,
             COALESCE(d.code, '') AS dept_code,
             COALESCE(d.name, '') AS dept_name
      FROM ticket_members tm
      JOIN users u ON u.id = tm.user_id
      LEFT JOIN departments d ON d.id = u.department_id
      WHERE tm.ticket_id = $1
      ORDER BY u.name ASC
    `, [ticketId]);
    return result.rows;
  }

  async replaceTicketMembers(ticketId, memberIds, addedById) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      await client.query('DELETE FROM ticket_members WHERE ticket_id = $1', [ticketId]);
      for (const userId of memberIds) {
        await client.query(`
          INSERT INTO ticket_members (ticket_id, user_id, added_by_id)
          VALUES ($1, $2, $3)
          ON CONFLICT (ticket_id, user_id) DO NOTHING
        `, [ticketId, userId, addedById]);
      }
      await client.query('COMMIT');
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
    return this.getTicketMembers(ticketId);
  }

  async getValidMemberUsers(userIds, companyId) {
    if (!userIds || userIds.length === 0) return [];
    const result = await pool.query(`
      SELECT id, name FROM users
      WHERE id = ANY($1::int[]) AND company_id = $2 AND is_active = TRUE
    `, [userIds, companyId]);
    return result.rows;
  }

  async getTicketProjectInfo(ticketId) {
    const result = await pool.query(`
      SELECT id, project_id, status, ticket_number, parent_ticket_id, archived_at
      FROM tickets WHERE id = $1
    `, [ticketId]);
    return result.rows[0] || null;
  }

  // ── Trello-style archiving (project tasks only) ───────────────────────────
  async archiveTicket(ticketId) {
    const result = await pool.query(
      `UPDATE tickets SET archived_at = NOW(), updated_at = NOW()
       WHERE id = $1 AND project_id IS NOT NULL AND archived_at IS NULL
       RETURNING id`,
      [ticketId]
    );
    return result.rows.length > 0;
  }

  async unarchiveTicket(ticketId) {
    const result = await pool.query(
      `UPDATE tickets SET archived_at = NULL, updated_at = NOW()
       WHERE id = $1 AND archived_at IS NOT NULL
       RETURNING id`,
      [ticketId]
    );
    return result.rows.length > 0;
  }

  async getArchivedProjectTickets(projectId) {
    const result = await pool.query(`
      SELECT t.id, t.title, t.status, t.priority, t.ticket_number,
             t.archived_at, t.created_at, t.due_date, t.project_id
      FROM tickets t
      WHERE t.project_id = $1 AND t.archived_at IS NOT NULL
      ORDER BY t.archived_at DESC
    `, [projectId]);
    return result.rows;
  }

  async isProjectTeamMember(projectId, userId) {
    if (!projectId) return false;
    const result = await pool.query(`
      SELECT 1 FROM project_members WHERE project_id = $1 AND user_id = $2
      UNION ALL
      SELECT 1 FROM project_observers WHERE project_id = $1 AND user_id = $2
      UNION ALL
      SELECT 1 FROM projects p WHERE p.id = $1 AND p.created_by_id = $2
      UNION ALL
      SELECT 1 FROM project_departments pd 
        JOIN users u ON u.department_id = pd.department_id 
        WHERE pd.project_id = $1 AND u.id = $2
      LIMIT 1
    `, [projectId, userId]);
    return result.rows.length > 0;
  }

  // ── Self-assign open ticket (employee only) ───────────────────────────────
  async selfAssign(ticketId, userId) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const result = await client.query(`
        UPDATE tickets
        SET assigned_to_id = $1, status = 'in_progress', version = COALESCE(version, 0) + 1
        WHERE id = $2 AND status = 'open' AND assigned_to_id IS NULL
        RETURNING id
      `, [userId, ticketId]);

      if (result.rows.length === 0) {
        await client.query('ROLLBACK');
        return null;
      }

      const row = await client.query(`SELECT * FROM tickets WHERE id = $1`, [ticketId]);
      const ticket = row.rows[0];
      if (ticket) {
        await this.insertOutbox({
          eventType: 'TICKET_ASSIGNED',
          ticketId,
          parentTicketId: ticket.parent_ticket_id,
          payload: { ticket },
          version: ticket.version || 1,
          actingUserId: userId,
        }, client);
      }
      await client.query('COMMIT');
      return ticket || null;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Manager assigns ticket to employee ───────────────────────────────────
  async assignToEmployee(ticketId, employeeId, user) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const check = await client.query(
        `SELECT
           t.assigned_dept_id,
           e.department_id AS employee_dept_id,
           e.company_id AS employee_company_id,
           e.is_active
         FROM tickets t
         JOIN users e ON e.id = $2
         WHERE t.id = $1`,
        [ticketId, employeeId]
      );

      const row = check.rows[0];
      if (!row || !row.is_active) {
        await client.query('ROLLBACK');
        throw { statusCode: 404, message: 'Employee not found' };
      }
      if (!user.see_all_companies && Number(row.employee_company_id) !== Number(user.company_id)) {
        await client.query('ROLLBACK');
        throw { statusCode: 403, message: 'Employee not in your company' };
      }
      if (Number(row.employee_dept_id) !== Number(row.assigned_dept_id)) {
        await client.query('ROLLBACK');
        throw { statusCode: 400, message: 'Employee not in ticket department' };
      }

      const assignableDepts = await this._getAssignableDepartmentIds(user);
      if (!this._canAssignInDepartment(row.assigned_dept_id, user, assignableDepts)) {
        await client.query('ROLLBACK');
        throw { statusCode: 403, message: 'You cannot assign this ticket' };
      }

      const result = await client.query(`
        UPDATE tickets
        SET assigned_to_id = $1, status = 'in_progress', version = COALESCE(version, 0) + 1
        WHERE id = $2
        RETURNING id
      `, [employeeId, ticketId]);

      if (result.rows.length === 0) {
        await client.query('ROLLBACK');
        return null;
      }

      const rowTicket = await client.query(`SELECT * FROM tickets WHERE id = $1`, [ticketId]);
      const ticket = rowTicket.rows[0];
      if (ticket) {
        await this.insertOutbox({
          eventType: 'TICKET_ASSIGNED',
          ticketId,
          parentTicketId: ticket.parent_ticket_id,
          payload: { ticket },
          version: ticket.version || 1,
          actingUserId: user.id,
        }, client);
      }
      await client.query('COMMIT');
      return ticket || null;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Transfer ticket to another department ─────────────────────────────────
  async transferTicket(ticketId, targetDeptId, user) {
    const result = await pool.query(`
      UPDATE tickets
      SET assigned_dept_id   = $1,
          transferred_from   = assigned_dept_id,
          transferred_at     = NOW(),
          assigned_to_id     = NULL,
          status             = 'open'
      WHERE id = $2
      RETURNING id
    `, [targetDeptId, ticketId]);

    if (result.rows.length === 0) return null;

    const row = await pool.query(`SELECT * FROM tickets WHERE id = $1`, [ticketId]);
    return row.rows[0] || null;
  }

  // ── Reopen ticket (creator, within 48h, once only) ────────────────────────
  async reopenTicket(ticketId, userId) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const ticket = await client.query(
        `SELECT * FROM tickets WHERE id = $1`, [ticketId]
      );
      if (ticket.rows.length === 0) throw new Error('Ticket not found');

      const t = ticket.rows[0];

      if (t.created_by_id !== userId) throw new Error('Only the creator can reopen this ticket');
      if (t.reopen_count >= 1) throw new Error('Ticket can only be reopened once');
      if (t.status !== 'closed') throw new Error('Only closed tickets can be reopened');

      const resolutionTime = t.closed_at || t.updated_at;
      const hoursSinceClosed = (Date.now() - new Date(resolutionTime).getTime()) / 36e5;
      if (hoursSinceClosed > 48) throw new Error('Reopen window of 48 hours has passed');

      // Reopen the master ticket
      await client.query(`
        UPDATE tickets
        SET status = 'in_progress', reopened_at = NOW(), reopen_count = reopen_count + 1, closed_by_id = NULL, closed_at = NULL,
            version = COALESCE(version, 0) + 1
        WHERE id = $1
      `, [ticketId]);

      // Recursively reopen all child tickets
      await client.query(`
        WITH RECURSIVE child_tickets AS (
          SELECT id FROM tickets WHERE parent_ticket_id = $1
          UNION ALL
          SELECT t.id FROM tickets t
          JOIN child_tickets ct ON t.parent_ticket_id = ct.id
        )
        UPDATE tickets
        SET status = 'in_progress', reopened_at = NOW(), closed_by_id = NULL, closed_at = NULL,
            version = COALESCE(version, 0) + 1
        WHERE id IN (SELECT id FROM child_tickets)
      `, [ticketId]);

      const row = await client.query(`SELECT * FROM tickets WHERE id = $1`, [ticketId]);
      const reopenedTicket = row.rows[0];

      if (reopenedTicket) {
        await this.insertOutbox({
          eventType: 'TICKET_REOPENED',
          ticketId,
          parentTicketId: reopenedTicket.parent_ticket_id || null,
          payload: { ticket: reopenedTicket },
          version: reopenedTicket.version || 1,
          actingUserId: userId,
        }, client);
      }

      await client.query('COMMIT');
      return reopenedTicket || null;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Get ticket comments ───────────────────────────────────────────────────
  async getComments(ticketId) {
    const result = await pool.query(`
      SELECT tc.*, u.name AS user_name, d.code AS dept_code
      FROM ticket_comments tc
      JOIN users u       ON u.id = tc.user_id
      JOIN departments d ON d.id = u.department_id
      WHERE tc.ticket_id = $1
      ORDER BY tc.created_at ASC
    `, [ticketId]);

    return result.rows;
  }

  // ── Add comment (with outbox) ──────────────────────────────────────────────
  async addComment(ticketId, userId, message) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const result = await client.query(`
        INSERT INTO ticket_comments (ticket_id, user_id, message)
        VALUES ($1, $2, $3) RETURNING *
      `, [ticketId, userId, message]);

      // Get current ticket version for outbox
      const ticketRow = await client.query(`SELECT version, parent_ticket_id FROM tickets WHERE id = $1`, [ticketId]);
      const version = ticketRow.rows[0]?.version || 1;
      const parentTicketId = ticketRow.rows[0]?.parent_ticket_id || null;

      await this.insertOutbox({
        eventType: 'COMMENT_ADDED',
        ticketId,
        parentTicketId,
        payload: { comment: result.rows[0] },
        version,
        actingUserId: userId,
      }, client);

      await client.query('COMMIT');
      return result.rows[0];
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Log action ───────────────────────────────────────────────────────────
  async logAction(ticketId, userId, action, oldValue, newValue, note) {
    await pool.query(`
      INSERT INTO ticket_logs (ticket_id, acted_by_id, action, old_value, new_value, note)
      VALUES ($1, $2, $3, $4, $5, $6)
    `, [ticketId, userId, action, oldValue, newValue, note]);
  }

  // ── Get departments list ──────────────────────────────────────────────────
  async getDepartments(companyId) {
    const result = await pool.query(
      `SELECT id, name, code, tier, parent_id FROM departments
       WHERE (company_id = $1 OR is_shared = TRUE) AND is_visible = TRUE
       ORDER BY tier, name`,
      [companyId]
    );
    return result.rows;
  }

  // ── Get employees in a department ────────────────────────────────────────
  async getEmployeesByDepartment(departmentId) {
    const result = await pool.query(`
      SELECT
        u.id,
        u.name,
        u.email,
        u.department_id,
        u.company_id,
        u.is_active,
        r.name AS role,
        d.code AS dept_code,
        d.name AS dept_name,
        u.reports_to,
        reporter.name AS reports_to_name
      FROM users u
      JOIN roles r ON r.id = u.role_id
      JOIN departments d ON d.id = u.department_id
      LEFT JOIN users reporter ON reporter.id = u.reports_to
      WHERE u.department_id = $1
        AND u.is_active = TRUE
      ORDER BY u.name ASC
    `, [departmentId]);

    return result.rows;
  }

  // ── Get all employees in a company ────────────────────────────────────────
  async getEmployeesByCompany(companyId) {
    const result = await pool.query(`
      SELECT
        u.id,
        u.name,
        u.email,
        u.department_id,
        u.company_id,
        u.is_active,
        r.name AS role,
        d.code AS dept_code,
        d.name AS dept_name,
        u.reports_to,
        reporter.name AS reports_to_name
      FROM users u
      JOIN roles r ON r.id = u.role_id
      JOIN departments d ON d.id = u.department_id
      LEFT JOIN users reporter ON reporter.id = u.reports_to
      WHERE u.company_id = $1
        AND u.is_active = TRUE
      ORDER BY u.name ASC
    `, [companyId]);

    return result.rows;
  }

  // ── Tickets created by this department and transferred out ───────────────
  async getSentTicketsByDepartment(departmentId) {
    const result = await pool.query(`
      SELECT
        t.id, t.title, t.description, t.status, t.priority,
        t.ticket_number,
        t.assigned_dept_id, t.created_by_dept, t.assigned_to_id,
        t.transferred_from, t.transferred_at,
        t.due_date, t.created_at, t.updated_at,
        t.reopen_count, t.closed_at,
        t.is_sub_ticket, t.overall_progress,

        creator.id   AS created_by_id,
        creator.name AS created_by_name,
        cd.code      AS created_by_dept_code,
        cd.name      AS created_by_dept_name,

        ad.id        AS assigned_dept_id,
        ad.code      AS assigned_dept_code,
        ad.name      AS assigned_dept_name,

        assignee.id   AS assigned_to_id,
        assignee.name AS assigned_to_name,
        reporter_assignee.name AS assigned_to_reports_to_name,
        reporter_creator.name AS created_by_reports_to_name,

        tf.code AS transferred_from_code,
        pt.title AS parent_ticket_title,
        pt.ticket_number AS parent_ticket_number,
        t.parent_ticket_id, t.ticket_type,

        -- Fetch department journey
        (
          SELECT json_agg(dept_info) FROM (
            SELECT DISTINCT ON (d.id) 
              d.id as id, d.code, d.name, tl.created_at
            FROM ticket_logs tl
            JOIN departments d ON (
              (tl.action = 'created' AND d.id = t.created_by_dept) OR
              (tl.action = 'transferred' AND d.name = tl.new_value) OR
              (tl.action = 'assigned' AND d.id = t.assigned_dept_id)
            )
            WHERE tl.ticket_id = t.id
            ORDER BY d.id, tl.created_at ASC
          ) dept_info
        ) AS dept_journey,

        ll.action      AS last_action,
        ll.created_at  AS last_updated_at,
        ll.acted_by_name AS last_acted_by_name
      FROM tickets t
      LEFT JOIN users       creator  ON creator.id  = t.created_by_id
      LEFT JOIN departments cd       ON cd.id        = t.created_by_dept
      LEFT JOIN departments ad       ON ad.id        = t.assigned_dept_id
      LEFT JOIN users  assignee ON assignee.id  = t.assigned_to_id
      LEFT JOIN users  reporter_assignee ON reporter_assignee.id = assignee.reports_to
      LEFT JOIN users  reporter_creator ON reporter_creator.id = creator.reports_to
      LEFT JOIN departments tf  ON tf.id        = t.transferred_from
      LEFT JOIN tickets pt     ON pt.id        = t.parent_ticket_id
      LEFT JOIN LATERAL (
        SELECT tl.action, tl.created_at, u.name as acted_by_name
        FROM ticket_logs tl
        JOIN users u ON u.id = tl.acted_by_id
        WHERE tl.ticket_id = t.id
        ORDER BY tl.created_at DESC
        LIMIT 1
      ) ll ON TRUE
      WHERE (t.created_by_dept = $1 OR t.transferred_from = $1)
        AND t.assigned_dept_id <> $1
        AND NOT EXISTS (
          -- Hide sub-tickets whose root master was disputed; the disputed
          -- master ticket is the single representative shown in the grid.
          WITH RECURSIVE root_finder AS (
            SELECT id, parent_ticket_id FROM tickets WHERE id = t.id
            UNION ALL
            SELECT p.id, p.parent_ticket_id FROM tickets p
            JOIN root_finder rf ON p.id = rf.parent_ticket_id
          )
          SELECT 1 FROM root_finder rf
          JOIN ticket_logs tl ON tl.ticket_id = rf.id AND tl.action = 'disputed'
          WHERE rf.parent_ticket_id IS NULL
        )
        AND NOT EXISTS (
          -- Hide sub-tickets whose root master is linked to a project; those
          -- tickets live only inside the project, never on the ticket board.
          WITH RECURSIVE proj_root AS (
            SELECT id, parent_ticket_id, project_id FROM tickets WHERE id = t.id
            UNION ALL
            SELECT p.id, p.parent_ticket_id, p.project_id FROM tickets p
            JOIN proj_root pr ON p.id = pr.parent_ticket_id
          )
          SELECT 1 FROM proj_root WHERE project_id IS NOT NULL
        )
      ORDER BY t.transferred_at DESC, t.created_at DESC
      LIMIT 100
    `, [departmentId]);

    return result.rows;
  }

  // ── Notification Persistence ─────────────────────────────────────────────
  async createNotification(userId, ticketId, message) {
    const result = await pool.query(`
      INSERT INTO notifications (user_id, ticket_id, message)
      VALUES ($1, $2, $3) RETURNING *
    `, [userId, ticketId, message]);
    return result.rows[0];
  }

  // Batch insert notifications for multiple users
  async createNotifications(userIds, ticketId, message) {
    if (!userIds.length) return [];

    // De-duplicate: skip users who already have an unread notification with same (ticket_id, message)
    const existing = await pool.query(`
      SELECT DISTINCT user_id FROM notifications
      WHERE user_id = ANY($1)
        AND ticket_id IS NOT DISTINCT FROM $2
        AND message = $3
        AND is_read = FALSE
    `, [userIds, ticketId, message]);
    const existingSet = new Set(existing.rows.map(r => r.user_id));
    const filtered = userIds.filter(id => !existingSet.has(id));
    if (!filtered.length) return [];

    const values = filtered.map((_, i) => `($${i * 3 + 1}, $${i * 3 + 2}, $${i * 3 + 3})`).join(', ');
    const params = filtered.flatMap(id => [id, ticketId, message]);
    const result = await pool.query(`
      INSERT INTO notifications (user_id, ticket_id, message)
      VALUES ${values} RETURNING *
    `, params);
    return result.rows;
  }

  async getUnreadCount(userId) {
    const result = await pool.query(`
      SELECT COUNT(*) AS count FROM notifications
      WHERE user_id = $1 AND is_read = FALSE
    `, [userId]);
    return parseInt(result.rows[0].count, 10);
  }

  // Batched version: returns { [userId]: count } for all given users in one query
  async getUnreadCounts(userIds) {
    if (!userIds.length) return {};
    const result = await pool.query(`
      SELECT user_id, COUNT(*) AS count FROM notifications
      WHERE user_id = ANY($1) AND is_read = FALSE
      GROUP BY user_id
    `, [userIds]);
    const counts = {};
    for (const row of result.rows) counts[row.user_id] = parseInt(row.count, 10);
    for (const id of userIds) if (counts[id] === undefined) counts[id] = 0;
    return counts;
  }

  // ── Find Users to Notify ─────────────────────────────────────────────────
  async getManagersByDepartment(departmentId) {
    const result = await pool.query(`
      SELECT u.id FROM users u
      JOIN roles r ON r.id = u.role_id
      WHERE u.department_id = $1 AND r.name = 'manager'
    `, [departmentId]);
    return result.rows.map(r => r.id);
  }

  async getTicketParticipants(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE root_finder AS (
        SELECT id, parent_ticket_id, created_by_id, assigned_to_id, created_by_dept, assigned_dept_id
        FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id, t.created_by_id, t.assigned_to_id, t.created_by_dept, t.assigned_dept_id
        FROM tickets t
        JOIN root_finder rf ON rf.parent_ticket_id = t.id
      ),
      root AS (
        SELECT id FROM root_finder WHERE parent_ticket_id IS NULL LIMIT 1
      ),
      all_tree_tickets AS (
        SELECT id, parent_ticket_id, created_by_id, assigned_to_id, created_by_dept, assigned_dept_id
        FROM tickets WHERE id = (SELECT id FROM root)
        UNION ALL
        SELECT t.id, t.parent_ticket_id, t.created_by_id, t.assigned_to_id, t.created_by_dept, t.assigned_dept_id
        FROM tickets t
        JOIN all_tree_tickets att ON att.id = t.parent_ticket_id
      )
      SELECT DISTINCT user_id FROM (
        -- All creators across the entire tree
        SELECT created_by_id AS user_id FROM all_tree_tickets
        UNION
        -- All direct assignees across the entire tree
        SELECT assigned_to_id FROM all_tree_tickets WHERE assigned_to_id IS NOT NULL
        UNION
        -- All sub-department assignees across the entire tree
        SELECT std.assigned_to_id FROM all_tree_tickets att
        JOIN sub_ticket_departments std ON std.ticket_id = att.id
        WHERE std.assigned_to_id IS NOT NULL
        UNION
        -- All users in departments involved anywhere in the tree
        SELECT u.id FROM users u
        WHERE u.department_id IN (
            SELECT created_by_dept FROM all_tree_tickets WHERE created_by_dept IS NOT NULL
            UNION
            SELECT assigned_dept_id FROM all_tree_tickets WHERE assigned_dept_id IS NOT NULL
            UNION
            SELECT department_id FROM sub_ticket_departments WHERE ticket_id IN (SELECT id FROM all_tree_tickets)
          )
        UNION
        -- Project team (members + observers + project departments) for project-linked tickets
        SELECT pm.user_id FROM project_members pm
        WHERE pm.project_id = (SELECT project_id FROM tickets WHERE id = (SELECT id FROM root))
        UNION
        SELECT po.user_id FROM project_observers po
        WHERE po.project_id = (SELECT project_id FROM tickets WHERE id = (SELECT id FROM root))
        UNION
        -- Task members (Trello-style team on the card)
        SELECT tm.user_id FROM ticket_members tm
        WHERE tm.ticket_id IN (SELECT id FROM all_tree_tickets)
        UNION
        SELECT u.id FROM users u
        WHERE u.department_id IN (
            SELECT pd.department_id FROM project_departments pd
            WHERE pd.project_id = (SELECT project_id FROM tickets WHERE id = (SELECT id FROM root))
          )
      ) sub
    `, [ticketId]);
    return result.rows.map(r => r.user_id);
  }

  // Narrower: only people directly involved in the ticket (for notification records, not socket events)
  async getTicketInvolvedUsers(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE root_finder AS (
        SELECT id, parent_ticket_id, created_by_id, assigned_to_id, created_by_dept, assigned_dept_id
        FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id, t.created_by_id, t.assigned_to_id, t.created_by_dept, t.assigned_dept_id
        FROM tickets t
        JOIN root_finder rf ON rf.parent_ticket_id = t.id
      ),
      root AS (
        SELECT id FROM root_finder WHERE parent_ticket_id IS NULL LIMIT 1
      ),
      all_tree_tickets AS (
        SELECT id, parent_ticket_id, created_by_id, assigned_to_id, created_by_dept, assigned_dept_id
        FROM tickets WHERE id = (SELECT id FROM root)
        UNION ALL
        SELECT t.id, t.parent_ticket_id, t.created_by_id, t.assigned_to_id, t.created_by_dept, t.assigned_dept_id
        FROM tickets t
        JOIN all_tree_tickets att ON att.id = t.parent_ticket_id
      )
      SELECT DISTINCT user_id FROM (
        SELECT created_by_id AS user_id FROM all_tree_tickets
        UNION
        SELECT assigned_to_id FROM all_tree_tickets WHERE assigned_to_id IS NOT NULL
        UNION
        SELECT std.assigned_to_id FROM all_tree_tickets att
        JOIN sub_ticket_departments std ON std.ticket_id = att.id
        WHERE std.assigned_to_id IS NOT NULL
      ) sub
    `, [ticketId]);
    return result.rows.map(r => r.user_id);
  }

  async getTicketParentChain(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE chain AS (
        SELECT id, parent_ticket_id
        FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id
        FROM tickets t
        JOIN chain c ON c.parent_ticket_id = t.id
      )
      SELECT id FROM chain
    `, [ticketId]);
    return result.rows.map(r => r.id);
  }

  // ── Get user by ID ───────────────────────────────────────────────────────
  async getUserById(userId) {
    const result = await pool.query(`
      SELECT u.id, u.name, u.email, u.department_id, u.company_id, u.is_active, r.name AS role
      FROM users u
      JOIN roles r ON r.id = u.role_id
      WHERE u.id = $1
    `, [userId]);
    return result.rows[0] || null;
  }

  async getDepartmentById(deptId) {
    const result = await pool.query(`
      SELECT id, name, code FROM departments WHERE id = $1
    `, [deptId]);
    return result.rows[0] || null;
  }

  // ── Get ticket logs/history ─────────────────────────────────────────────
  async getTicketLogs(ticketId) {
    const result = await pool.query(`
      SELECT 
        tl.id, tl.ticket_id, tl.action, tl.old_value, tl.new_value, tl.note, tl.created_at,
        u.id AS acted_by_id,
        u.name AS acted_by_name,
        d.code AS dept_code,
        d.name AS dept_name
      FROM ticket_logs tl
      LEFT JOIN users u ON u.id = tl.acted_by_id
      LEFT JOIN departments d ON d.id = u.department_id
      WHERE tl.ticket_id = $1
      ORDER BY tl.created_at ASC
      LIMIT 200
    `, [ticketId]);

    return result.rows;
  }

  // ── Sub-Ticket: get department assignments ────────────────────────────────
  async getSubTicketDepartments(ticketId) {
    const result = await pool.query(`
      SELECT
        std.id, std.ticket_id, std.department_id, std.task_description,
        std.status, std.progress_percent, std.assigned_to_id, std.completed_at,
        std.created_at, std.updated_at,
        d.name AS department_name, d.code AS department_code,
        u.name AS assigned_to_name
      FROM sub_ticket_departments std
      JOIN departments d ON d.id = std.department_id
      LEFT JOIN users u ON u.id = std.assigned_to_id
      WHERE std.ticket_id = $1
      ORDER BY d.name ASC
    `, [ticketId]);
    return result.rows;
  }

  async enrichTicketWithSubData(ticket) {
    if (!ticket || !ticket.is_sub_ticket) return ticket;
    const departments = await this.getSubTicketDepartments(ticket.id);
    ticket.sub_departments = departments;
    ticket.department_count = departments.length;
    ticket.completed_department_count = departments.filter(d => d.status === 'approved').length;
    return ticket;
  }

  async enrichTicketsWithSubData(tickets) {
    const subTickets = tickets.filter(t => t.is_sub_ticket);
    if (subTickets.length === 0) return tickets;

    const ids = subTickets.map(t => t.id);
    const result = await pool.query(`
      SELECT
        std.id, std.ticket_id, std.department_id, std.task_description,
        std.status, std.progress_percent, std.assigned_to_id, std.completed_at,
        d.name AS department_name, d.code AS department_code,
        u.name AS assigned_to_name
      FROM sub_ticket_departments std
      JOIN departments d ON d.id = std.department_id
      LEFT JOIN users u ON u.id = std.assigned_to_id
      WHERE std.ticket_id = ANY($1::int[])
      ORDER BY std.ticket_id, d.name ASC
    `, [ids]);

    const byTicket = {};
    for (const row of result.rows) {
      if (!byTicket[row.ticket_id]) byTicket[row.ticket_id] = [];
      byTicket[row.ticket_id].push(row);
    }

    return tickets.map(t => {
      if (!t.is_sub_ticket) return t;
      const depts = byTicket[t.id] || [];
      return {
        ...t,
        sub_departments: depts,
        department_count: depts.length,
        completed_department_count: depts.filter(d => d.status === 'approved').length,
      };
    });
  }

  async _recalculateSubTicketProgress(ticketId, client = pool) {
    const agg = await client.query(`
      SELECT
        COALESCE(ROUND(AVG(progress_percent)), 0)::int AS avg_progress,
        COUNT(*) FILTER (WHERE status IN ('approved')) AS approved_count,
        COUNT(*) AS total_count,
        COUNT(*) FILTER (WHERE status IN ('in_progress', 'pending_approval')) AS in_progress_count
      FROM sub_ticket_departments
      WHERE ticket_id = $1
    `, [ticketId]);

    const { avg_progress, approved_count, total_count, in_progress_count } = agg.rows[0];
    let newStatus = 'open';
    if (Number(approved_count) === Number(total_count) && total_count > 0) {
      newStatus = 'closed';
    } else if (Number(in_progress_count) > 0 || Number(avg_progress) > 0) {
      newStatus = 'in_progress';
    }

    await client.query(`
      UPDATE tickets
      SET overall_progress = $1, status = $2, version = COALESCE(version, 0) + 1
      WHERE id = $3 AND is_sub_ticket = TRUE
    `, [avg_progress, newStatus, ticketId]);

    if (newStatus === 'in_progress') {
      await client.query(`
        WITH RECURSIVE ancestors AS (
          SELECT parent_ticket_id FROM tickets WHERE id = $1 AND parent_ticket_id IS NOT NULL
          UNION ALL
          SELECT t.parent_ticket_id FROM tickets t
          JOIN ancestors a ON t.id = a.parent_ticket_id
          WHERE t.parent_ticket_id IS NOT NULL
        )
        UPDATE tickets SET status = 'in_progress', updated_at = NOW()
        WHERE id IN (SELECT parent_ticket_id FROM ancestors) AND status = 'open'
      `, [ticketId]);
    }

    return { avg_progress, newStatus, approved_count };
  }

  async createSubTicket({ title, description, priority, dueDate, createdBy, departments, parentTicketId = null, projectId = null }) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      // Keep multi-task sub-tickets inside their project too: inherit the
      // parent's project when one exists and none was passed explicitly.
      let effectiveProjectId = null;
      if (projectId != null) {
        effectiveProjectId = Number(projectId);
      } else if (parentTicketId != null) {
        const parentProjRes = await client.query(
          `SELECT project_id FROM tickets WHERE id = $1`,
          [parentTicketId]
        );
        const parentProjectId = parentProjRes.rows[0]?.project_id;
        if (parentProjectId != null) effectiveProjectId = parentProjectId;
      }

      const ticketResult = await client.query(`
        INSERT INTO tickets
          (title, description, priority, assigned_dept_id, due_date,
           created_by_id, created_by_dept, assigned_to_id, status, is_sub_ticket, overall_progress, parent_ticket_id, ticket_type, version, project_id)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'in_progress', TRUE, 0, $9, 'multi_task', 1, $10)
        RETURNING id
      `, [
        title, description, priority,
        createdBy.department_id,
        dueDate || null,
        createdBy.id,
        createdBy.department_id,
        createdBy.id,
        parentTicketId,
        effectiveProjectId || null
      ]);

      const ticketId = ticketResult.rows[0].id;

      for (const dept of departments) {
        await client.query(`
          INSERT INTO sub_ticket_departments
            (ticket_id, department_id, task_description, status, progress_percent, version)
          VALUES ($1, $2, $3, 'open', 0, 1)
        `, [ticketId, dept.departmentId, dept.taskDescription]);
      }

      // Outbox: emit after commit
      const ticketData = await this.getTicketDetails(ticketId);
      const enriched = await this.enrichTicketWithSubData(ticketData);
        await this.insertOutbox({
          eventType: 'SUB_TICKET_CREATED',
          ticketId,
          parentTicketId: parentTicketId || null,
          payload: { ticket: enriched },
          version: 1,
          actingUserId: createdBy.id,
        }, client);

      await client.query('COMMIT');
      return enriched;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async updateSubDeptProgress(ticketId, departmentId, { status }) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const updates = [];
      const params = [ticketId, departmentId];
      let paramIdx = 3;
      const now = new Date();

      if (status != null) {
        updates.push(`status = $${paramIdx}`);
        params.push(status);
        paramIdx++;
        if (status === 'approved') {
          updates.push(`progress_percent = 100`);
          updates.push(`updated_at = NOW()`);
          updates.push(`version = COALESCE(version, 0) + 1`);
        } else if (status === 'pending_approval') {
          updates.push(`progress_percent = 100`);
          updates.push(`updated_at = NOW()`);
          updates.push(`version = COALESCE(version, 0) + 1`);
        } else if (status === 'in_progress') {
          updates.push(`progress_percent = GREATEST(progress_percent, 1)`);
          updates.push(`version = COALESCE(version, 0) + 1`);
        } else if (status === 'open') {
          updates.push(`version = COALESCE(version, 0) + 1`);
        }
      }

      if (updates.length === 0) {
        throw new Error('No updates provided');
      }

      const result = await client.query(`
        UPDATE sub_ticket_departments
        SET ${updates.join(', ')}
        WHERE ticket_id = $1 AND department_id = $2
        RETURNING *
      `, params);

      if (result.rows.length === 0) {
        throw new Error('Department assignment not found');
      }

      await this._recalculateSubTicketProgress(ticketId, client);

      // Outbox for sub-ticket progress update
      const ticketData = await this.getTicketDetails(ticketId);
      const enriched = await this.enrichTicketWithSubData(ticketData);
      if (enriched) {
        await this.insertOutbox({
          eventType: 'SUB_TICKET_PROGRESS',
          ticketId,
          parentTicketId: enriched.parent_ticket_id || null,
          payload: { ticket: enriched },
          version: enriched.version || 1,
          actingUserId: null,
        }, client);
      }

      await client.query('COMMIT');
      return enriched;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async assignSubDeptToEmployee(ticketId, departmentId, employeeId, user) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const check = await client.query(
        `SELECT u.department_id AS employee_dept_id,
                u.company_id AS employee_company_id,
                u.is_active
         FROM users u
         WHERE u.id = $1`,
        [employeeId]
      );

      const row = check.rows[0];
      if (!row || !row.is_active) {
        await client.query('ROLLBACK');
        throw { statusCode: 404, message: 'Employee not found' };
      }
      if (!user.see_all_companies && Number(row.employee_company_id) !== Number(user.company_id)) {
        await client.query('ROLLBACK');
        throw { statusCode: 403, message: 'Employee not in your company' };
      }
      if (Number(row.employee_dept_id) !== Number(departmentId)) {
        await client.query('ROLLBACK');
        throw { statusCode: 400, message: 'Employee not in department task' };
      }

      const assignableDepts = await this._getAssignableDepartmentIds(user);
      if (!this._canAssignInDepartment(departmentId, user, assignableDepts)) {
        await client.query('ROLLBACK');
        throw { statusCode: 403, message: 'You cannot assign this department task' };
      }

      const result = await client.query(`
        UPDATE sub_ticket_departments
        SET assigned_to_id = $1,
            status = 'in_progress',
            progress_percent = GREATEST(progress_percent, 1),
            updated_at = NOW(),
            version = COALESCE(version, 0) + 1
        WHERE ticket_id = $2 AND department_id = $3
        RETURNING *
      `, [employeeId, ticketId, departmentId]);

      if (result.rows.length === 0) {
        await client.query('ROLLBACK');
        throw new Error('Department assignment not found');
      }

      await this._recalculateSubTicketProgress(ticketId, client);

      const ticketData = await this.getTicketDetails(ticketId);
      const enriched = await this.enrichTicketWithSubData(ticketData);
      if (enriched) {
        await this.insertOutbox({
          eventType: 'SUB_TICKET_ASSIGNED',
          ticketId,
          parentTicketId: enriched.parent_ticket_id || null,
          payload: { ticket: enriched },
          version: enriched.version || 1,
          actingUserId: user.id,
        }, client);
      }

      await client.query('COMMIT');
      return enriched;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async completeSubTicket(ticketId, userId) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      await client.query(`
        UPDATE sub_ticket_departments
        SET status = 'closed', completed_at = NOW(), updated_at = NOW(),
            version = COALESCE(version, 0) + 1
        WHERE ticket_id = $1 AND status = 'approved'
      `, [ticketId]);

      await client.query(`
        UPDATE tickets
        SET status = 'closed', overall_progress = 100, closed_at = NOW(),
            version = COALESCE(version, 0) + 1
        WHERE id = $1 AND is_sub_ticket = TRUE
      `, [ticketId]);

      const ticketData = await this.getTicketDetails(ticketId);
      const enriched = await this.enrichTicketWithSubData(ticketData);
      if (enriched) {
        await this.insertOutbox({
          eventType: 'SUB_TICKET_COMPLETED',
          ticketId,
          parentTicketId: enriched.parent_ticket_id || null,
          payload: { ticket: enriched },
          version: enriched.version || 1,
          actingUserId: userId,
        }, client);
      }

      await client.query('COMMIT');
      return enriched;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // Close all sub-tickets (and their department tasks) of a master ticket.
  // Used when a manager disputes a ticket, so the whole tree lands in Closed.
  async closeAllSubTickets(ticketId, userId) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const children = await client.query(`
        SELECT id FROM tickets
        WHERE parent_ticket_id = $1 AND status != 'closed'
      `, [ticketId]);

      const closedIds = [];
      for (const child of children.rows) {
        const childId = child.id;

        await client.query(`
          UPDATE sub_ticket_departments
          SET status = 'closed', completed_at = NOW(), updated_at = NOW(),
              version = COALESCE(version, 0) + 1
          WHERE ticket_id = $1 AND status != 'closed'
        `, [childId]);

        await client.query(`
          UPDATE tickets
          SET status = 'closed', overall_progress = 100, closed_at = NOW(),
              version = COALESCE(version, 0) + 1
          WHERE id = $1 AND is_sub_ticket = TRUE AND status != 'closed'
        `, [childId]);

        const ticketData = await this.getTicketDetails(childId);
        const enriched = await this.enrichTicketWithSubData(ticketData);
        if (enriched) {
          await this.insertOutbox({
            eventType: 'SUB_TICKET_COMPLETED',
            ticketId: childId,
            parentTicketId: ticketId,
            payload: { ticket: enriched },
            version: enriched.version || 1,
            actingUserId: userId,
          }, client);
        }
        closedIds.push(childId);
      }

      await client.query('COMMIT');
      return closedIds;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async reopenSubDept(ticketId, departmentId, nextDeptId) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      await client.query(`
        UPDATE sub_ticket_departments
        SET status = 'in_progress', progress_percent = 1,
            completed_at = NULL, updated_at = NOW(),
            version = COALESCE(version, 0) + 1
        WHERE ticket_id = $1 AND department_id = $2
      `, [ticketId, departmentId]);



      const ticketData = await this.getTicketDetails(ticketId);
      const enriched = await this.enrichTicketWithSubData(ticketData);
      if (enriched) {
        await this.insertOutbox({
          eventType: 'SUB_TICKET_REOPENED',
          ticketId,
          parentTicketId: enriched.parent_ticket_id || null,
          payload: { ticket: enriched },
          version: enriched.version || 1,
          actingUserId: null,
        }, client);
      }

      await client.query('COMMIT');
      return enriched;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Get analytics grouped by department ──────────────────────────────────
  // ── Team performance analytics (per-employee) ─────────────────────────────
  // One row per active user in scope, with task counts taken from both main
  // ticket assignments and sub-department assignments.
  async getTeamAnalytics({
    departmentId = null,
    managerId = null,
    companyId = null,
    seeAllCompanies = false,
  } = {}) {
    const result = await pool.query(`
      WITH work AS (
        SELECT t.assigned_to_id AS user_id, t.id AS ticket_id,
               t.status, t.priority, t.created_at, t.closed_at, t.due_date
        FROM tickets t
        WHERE t.assigned_to_id IS NOT NULL AND t.project_id IS NULL
        UNION ALL
        SELECT sd.assigned_to_id, t.id,
               CASE sd.status
                 WHEN 'approved' THEN 'closed'
                 WHEN 'open' THEN 'open'
                 ELSE 'in_progress'
               END,
               t.priority, sd.created_at,
               CASE WHEN sd.status = 'approved' THEN sd.updated_at ELSE NULL END,
               t.due_date
        FROM sub_ticket_departments sd
        JOIN tickets t ON t.id = sd.ticket_id
        WHERE sd.assigned_to_id IS NOT NULL AND t.project_id IS NULL
        UNION ALL
        SELECT pt.assigned_to_id, pt.id,
               CASE pt.status
                 WHEN 'done' THEN 'closed'
                 WHEN 'todo' THEN 'open'
                 ELSE 'in_progress'
               END,
               pt.priority, pt.created_at,
               CASE WHEN pt.status = 'done' THEN pt.updated_at ELSE NULL END,
               pt.due_date
        FROM project_tasks pt
        WHERE pt.assigned_to_id IS NOT NULL
      ),
      created AS (
        SELECT user_id, SUM(created_count)::int AS created_count
        FROM (
          SELECT created_by_id AS user_id, COUNT(*)::int AS created_count
          FROM tickets
          WHERE created_by_id IS NOT NULL AND project_id IS NULL
          GROUP BY created_by_id
          UNION ALL
          SELECT created_by_id, COUNT(*)::int
          FROM project_tasks
          WHERE created_by_id IS NOT NULL
          GROUP BY created_by_id
        ) raw_created
        GROUP BY user_id
      ),
      agg AS (
        SELECT user_id,
          COUNT(*)::int AS assigned_total,
          COUNT(*) FILTER (WHERE status = 'open')::int AS open,
          COUNT(*) FILTER (WHERE status = 'in_progress')::int AS in_progress,
          COUNT(*) FILTER (WHERE status = 'closed')::int AS closed,
          COUNT(*) FILTER (
            WHERE due_date IS NOT NULL AND due_date < CURRENT_DATE AND status <> 'closed'
          )::int AS overdue,
          COUNT(*) FILTER (WHERE priority = 'urgent' AND status <> 'closed')::int AS urgent,
          COUNT(*) FILTER (WHERE priority = 'high' AND status <> 'closed')::int AS high_priority,
          COUNT(*) FILTER (
            WHERE status = 'closed' AND (due_date IS NULL OR closed_at::date <= due_date)
          )::int AS on_time_closed,
          ROUND(
            (AVG(EXTRACT(EPOCH FROM (closed_at - created_at)) / 3600.0)
               FILTER (WHERE closed_at IS NOT NULL))::numeric,
            1
          ) AS avg_resolution_hours
        FROM work
        GROUP BY user_id
      )
      SELECT
        u.id AS user_id, u.name, u.email, u.designation,
        u.role_id, r.name AS role,
        u.department_id,
        COALESCE(d.name, '') AS department_name,
        COALESCE(d.code, '') AS department_code,
        u.reports_to,
        COALESCE(a.assigned_total, 0) AS assigned_total,
        COALESCE(a.open, 0) AS open,
        COALESCE(a.in_progress, 0) AS in_progress,
        COALESCE(a.closed, 0) AS closed,
        COALESCE(a.overdue, 0) AS overdue,
        COALESCE(a.urgent, 0) AS urgent,
        COALESCE(a.high_priority, 0) AS high_priority,
        COALESCE(a.on_time_closed, 0) AS on_time_closed,
        COALESCE(a.avg_resolution_hours, 0) AS avg_resolution_hours,
        COALESCE(c.created_count, 0) AS created_total
      FROM users u
      JOIN roles r ON r.id = u.role_id
      LEFT JOIN departments d ON d.id = u.department_id
      LEFT JOIN agg a ON a.user_id = u.id
      LEFT JOIN created c ON c.user_id = u.id
      WHERE u.is_active = TRUE
        AND (
          $1::int IS NULL
          OR u.department_id = $1
          OR u.reports_to = $2
          OR u.id = $2
        )
        AND ($3::boolean OR u.company_id = $4)
      ORDER BY COALESCE(a.assigned_total, 0) DESC, u.name ASC
    `, [departmentId, managerId, seeAllCompanies, companyId]);
    return result.rows;
  }

  // ── 8-week created vs closed trend for the same scope ─────────────────────
  async getTeamTrend({
    departmentId = null,
    managerId = null,
    companyId = null,
    seeAllCompanies = false,
    weeks = 8,
  } = {}) {
    const result = await pool.query(`
      WITH vis AS (
        SELECT u.id FROM users u
        WHERE u.is_active = TRUE
          AND (
            $1::int IS NULL
            OR u.department_id = $1
            OR u.reports_to = $2
            OR u.id = $2
          )
          AND ($3::boolean OR u.company_id = $4)
      ),
      weeks AS (
        SELECT generate_series(
          date_trunc('week', NOW()) - (($5::int - 1) * interval '1 week'),
          date_trunc('week', NOW()),
          interval '1 week'
        ) AS week_start
      ),
      created AS (
        SELECT week_start, SUM(c)::int AS c
        FROM (
          SELECT date_trunc('week', t.created_at) AS week_start, COUNT(*)::int AS c
          FROM tickets t
          WHERE t.project_id IS NULL AND t.assigned_to_id IN (SELECT id FROM vis)
          GROUP BY 1
          UNION ALL
          SELECT date_trunc('week', pt.created_at) AS week_start, COUNT(*)::int AS c
          FROM project_tasks pt
          WHERE pt.assigned_to_id IN (SELECT id FROM vis)
          GROUP BY 1
        ) raw_created
        GROUP BY week_start
      ),
      closed AS (
        SELECT week_start, SUM(c)::int AS c
        FROM (
          SELECT date_trunc('week', t.closed_at) AS week_start, COUNT(*)::int AS c
          FROM tickets t
          WHERE t.project_id IS NULL
            AND t.closed_at IS NOT NULL
            AND t.assigned_to_id IN (SELECT id FROM vis)
          GROUP BY 1
          UNION ALL
          SELECT date_trunc('week', pt.updated_at) AS week_start, COUNT(*)::int AS c
          FROM project_tasks pt
          WHERE pt.status = 'done'
            AND pt.assigned_to_id IN (SELECT id FROM vis)
          GROUP BY 1
        ) raw_closed
        GROUP BY week_start
      )
      SELECT to_char(w.week_start, 'YYYY-MM-DD') AS week_start,
             COALESCE(cr.c, 0) AS created,
             COALESCE(cl.c, 0) AS closed
      FROM weeks w
      LEFT JOIN created cr ON cr.week_start = w.week_start
      LEFT JOIN closed cl ON cl.week_start = w.week_start
      ORDER BY w.week_start ASC
    `, [departmentId, managerId, seeAllCompanies, companyId, weeks]);
    return result.rows;
  }

  // ── KPI scorecard (per-person, with check & balance signals) ──────────────
  // `days` = 0 means all-time. Closed/created/dispute metrics are limited to
  // the window; open/overdue/stale are current snapshots.
  async getKpiScorecard({
    departmentId = null,
    managerId = null,
    companyId = null,
    seeAllCompanies = false,
    days = 90,
  } = {}) {
    const result = await pool.query(`
      WITH vis AS (
        SELECT u.id FROM users u
        WHERE u.is_active = TRUE
          AND (
            $1::int IS NULL
            OR u.department_id = $1
            OR u.reports_to = $2
            OR u.id = $2
          )
          AND ($3::boolean OR u.company_id = $4)
      ),
      bounds AS (
        SELECT CASE
          WHEN $5::int > 0 THEN NOW() - ($5::int * INTERVAL '1 day')
          ELSE NULL
        END AS cutoff
      ),
      work AS (
        SELECT t.assigned_to_id AS user_id, t.id AS item_id,
               t.status, t.priority, t.created_at, t.closed_at, t.due_date,
               COALESCE(t.reopen_count, 0) AS reopen_count
        FROM tickets t CROSS JOIN bounds b
        WHERE t.assigned_to_id IS NOT NULL AND t.project_id IS NULL
          AND (t.status <> 'closed' OR b.cutoff IS NULL OR t.closed_at >= b.cutoff)

        UNION ALL

        SELECT sd.assigned_to_id, t.id,
               CASE sd.status
                 WHEN 'approved' THEN 'closed'
                 WHEN 'open' THEN 'open'
                 ELSE 'in_progress'
               END,
               t.priority, sd.created_at,
               CASE WHEN sd.status = 'approved' THEN sd.updated_at ELSE NULL END,
               t.due_date, 0
        FROM sub_ticket_departments sd
        JOIN tickets t ON t.id = sd.ticket_id
        CROSS JOIN bounds b
        WHERE sd.assigned_to_id IS NOT NULL AND t.project_id IS NULL
          AND (sd.status <> 'approved' OR b.cutoff IS NULL OR sd.updated_at >= b.cutoff)

        UNION ALL

        SELECT pt.assigned_to_id, pt.id,
               CASE pt.status
                 WHEN 'done' THEN 'closed'
                 WHEN 'todo' THEN 'open'
                 ELSE 'in_progress'
               END,
               pt.priority, pt.created_at,
               CASE WHEN pt.status = 'done' THEN pt.updated_at ELSE NULL END,
               pt.due_date, 0
        FROM project_tasks pt CROSS JOIN bounds b
        WHERE pt.assigned_to_id IS NOT NULL
          AND (pt.status <> 'done' OR b.cutoff IS NULL OR pt.updated_at >= b.cutoff)
      ),
      created AS (
        SELECT user_id, SUM(c)::int AS created_count
        FROM (
          SELECT t.created_by_id AS user_id, COUNT(*)::int AS c
          FROM tickets t CROSS JOIN bounds b
          WHERE t.created_by_id IS NOT NULL AND t.project_id IS NULL
            AND (b.cutoff IS NULL OR t.created_at >= b.cutoff)
          GROUP BY 1
          UNION ALL
          SELECT pt.created_by_id, COUNT(*)::int
          FROM project_tasks pt CROSS JOIN bounds b
          WHERE pt.created_by_id IS NOT NULL
            AND (b.cutoff IS NULL OR pt.created_at >= b.cutoff)
          GROUP BY 1
        ) raw_created
        GROUP BY user_id
      ),
      disputes_against AS (
        SELECT t.assigned_to_id AS user_id, COUNT(*)::int AS c
        FROM ticket_disputes d
        JOIN tickets t ON t.id = d.ticket_id
        CROSS JOIN bounds b
        WHERE t.assigned_to_id IS NOT NULL
          AND (b.cutoff IS NULL OR d.created_at >= b.cutoff)
        GROUP BY 1
      ),
      disputes_raised AS (
        SELECT d.raised_by_id AS user_id, COUNT(*)::int AS c
        FROM ticket_disputes d CROSS JOIN bounds b
        WHERE b.cutoff IS NULL OR d.created_at >= b.cutoff
        GROUP BY 1
      ),
      agg AS (
        SELECT user_id,
          COUNT(*)::int AS assigned_total,
          COUNT(*) FILTER (WHERE status = 'open')::int AS open,
          COUNT(*) FILTER (WHERE status = 'in_progress')::int AS in_progress,
          COUNT(*) FILTER (WHERE status = 'closed')::int AS closed,
          COUNT(*) FILTER (
            WHERE status <> 'closed' AND due_date IS NOT NULL AND due_date < CURRENT_DATE
          )::int AS overdue,
          COUNT(*) FILTER (
            WHERE status <> 'closed' AND created_at < NOW() - INTERVAL '7 days'
          )::int AS stale,
          COUNT(*) FILTER (WHERE status <> 'closed' AND priority = 'urgent')::int AS urgent,
          COUNT(*) FILTER (WHERE status <> 'closed' AND priority = 'high')::int AS high_priority,
          COUNT(*) FILTER (WHERE reopen_count > 0)::int AS reopened,
          COUNT(*) FILTER (
            WHERE status = 'closed' AND due_date IS NOT NULL
          )::int AS due_dated_closed,
          COUNT(*) FILTER (
            WHERE status = 'closed' AND due_date IS NOT NULL AND closed_at::date <= due_date
          )::int AS on_time_closed,
          COALESCE(ROUND(
            (AVG(EXTRACT(EPOCH FROM (closed_at - created_at)) / 3600.0)
               FILTER (WHERE status = 'closed' AND closed_at IS NOT NULL))::numeric,
            1
          ), 0) AS avg_resolution_hours
        FROM work
        GROUP BY user_id
      )
      SELECT
        u.id AS user_id, u.name, u.email, u.designation,
        u.role_id, r.name AS role,
        u.department_id,
        COALESCE(d.name, '') AS department_name,
        COALESCE(d.code, '') AS department_code,
        u.reports_to,
        COALESCE(a.assigned_total, 0) AS assigned_total,
        COALESCE(a.open, 0) AS open,
        COALESCE(a.in_progress, 0) AS in_progress,
        COALESCE(a.closed, 0) AS closed,
        COALESCE(a.overdue, 0) AS overdue,
        COALESCE(a.stale, 0) AS stale,
        COALESCE(a.urgent, 0) AS urgent,
        COALESCE(a.high_priority, 0) AS high_priority,
        COALESCE(a.reopened, 0) AS reopened,
        COALESCE(a.due_dated_closed, 0) AS due_dated_closed,
        COALESCE(a.on_time_closed, 0) AS on_time_closed,
        COALESCE(a.avg_resolution_hours, 0) AS avg_resolution_hours,
        COALESCE(c.created_count, 0) AS created_total,
        COALESCE(da.c, 0) AS disputes_against,
        COALESCE(dr.c, 0) AS disputes_raised
      FROM users u
      JOIN roles r ON r.id = u.role_id
      LEFT JOIN departments d ON d.id = u.department_id
      LEFT JOIN agg a ON a.user_id = u.id
      LEFT JOIN created c ON c.user_id = u.id
      LEFT JOIN disputes_against da ON da.user_id = u.id
      LEFT JOIN disputes_raised dr ON dr.user_id = u.id
      WHERE u.id IN (SELECT id FROM vis)
      ORDER BY COALESCE(a.assigned_total, 0) DESC, u.name ASC
    `, [departmentId, managerId, seeAllCompanies, companyId, days]);
    return result.rows;
  }

  async getAnalyticsByDepartment(user) {
    const result = await pool.query(`
      SELECT
        d.id AS dept_id,
        d.code AS dept_code,
        d.name AS dept_name,
        COUNT(t.id)                                          AS total,
        COUNT(t.id) FILTER (WHERE t.status = 'open')        AS open,
        COUNT(t.id) FILTER (WHERE t.status = 'in_progress') AS in_progress,

        COUNT(t.id) FILTER (WHERE t.status = 'closed')      AS closed,
        COUNT(t.id) FILTER (WHERE t.priority = 'urgent')    AS urgent,
        COUNT(t.id) FILTER (WHERE t.priority = 'high')      AS high_priority,
        COUNT(t.id) FILTER (WHERE t.due_date < NOW() AND t.status NOT IN ('closed')) AS overdue,
        ROUND(AVG(EXTRACT(EPOCH FROM (COALESCE(t.closed_at, t.updated_at) - t.created_at)) / 3600)::numeric, 2) AS avg_resolution_hours
      FROM departments d
      LEFT JOIN tickets t ON t.assigned_dept_id = d.id
      WHERE t.project_id IS NULL
        AND d.is_visible = TRUE
        AND ($1::boolean OR (d.company_id = $2 OR d.is_shared = TRUE))
      GROUP BY d.id, d.code, d.name
      ORDER BY d.name ASC
    `, [user.see_all_companies || false, user.company_id]);

    return result.rows;
  }

  // ── Check if department already exists in project tree ──────────────────────
  async isDepartmentUsedInTree(ticketId, deptId) {
    const result = await pool.query(`
      WITH RECURSIVE subtree AS (
        SELECT id, parent_ticket_id, assigned_dept_id FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id, t.assigned_dept_id
        FROM tickets t JOIN subtree s ON t.parent_ticket_id = s.id
      )
      SELECT EXISTS (SELECT 1 FROM subtree WHERE assigned_dept_id = $2) AS used
    `, [ticketId, deptId]);
    return result.rows[0].used;
  }

  // ── Check if ticket has any active (not completed/closed) descendants ──────
  async hasActiveChildren(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE descendants AS (
        SELECT id, status FROM tickets WHERE parent_ticket_id = $1
        UNION ALL
        SELECT t.id, t.status FROM tickets t
        JOIN descendants d ON t.parent_ticket_id = d.id
      )
      SELECT EXISTS (SELECT 1 FROM descendants WHERE status NOT IN ('closed')) AS active
    `, [ticketId]);
    return result.rows[0].active;
  }

  // ── Check if all direct children are completed/closed ──────────────────────
  async allChildrenCompleted(ticketId) {
    const result = await pool.query(`
      SELECT COUNT(*)::int AS total,
             COUNT(*) FILTER (WHERE status = 'closed')::int AS done
      FROM tickets WHERE parent_ticket_id = $1
    `, [ticketId]);
    const row = result.rows[0];
    return row.total > 0 && row.total === row.done;
  }

  // ── Update a parent ticket's status (used for propagation) ──────────────
  async updateParentTicketStatus(ticketId, newStatus) {
    const result = await pool.query(`
      UPDATE tickets SET status = $1, updated_at = NOW()
      WHERE id = $2 AND status != $1
      RETURNING id, ticket_number, title, status
    `, [newStatus, ticketId]);
    return result.rows[0] || null;
  }

  // ── Update all ancestors to in_progress in one recursive CTE ──────────
  async updateParentChain(ticketId, newStatus) {
    const result = await pool.query(`
      WITH RECURSIVE ancestors AS (
        SELECT parent_ticket_id FROM tickets WHERE id = $1 AND parent_ticket_id IS NOT NULL
        UNION ALL
        SELECT t.parent_ticket_id FROM tickets t
        JOIN ancestors a ON t.id = a.parent_ticket_id
        WHERE t.parent_ticket_id IS NOT NULL
      ),
      updated AS (
        UPDATE tickets SET status = $2, updated_at = NOW(), version = COALESCE(version, 0) + 1
        WHERE id IN (SELECT parent_ticket_id FROM ancestors)
          AND status != $2
        RETURNING id, ticket_number, title, status
      )
      SELECT id, ticket_number, title, status FROM updated
    `, [ticketId, newStatus]);
    return result.rows.map(r => ({ parentId: r.id, ticket_number: r.ticket_number, title: r.title, newStatus }));
  }

  // ── Get all ancestors bottom-up (immediate parent first) ──────────────
  async getParentChain(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE ancestors AS (
        SELECT parent_ticket_id AS id, 1 AS depth
        FROM tickets WHERE id = $1 AND parent_ticket_id IS NOT NULL
        UNION ALL
        SELECT t.parent_ticket_id, a.depth + 1
        FROM tickets t
        JOIN ancestors a ON t.id = a.id
        WHERE t.parent_ticket_id IS NOT NULL
      )
      SELECT a.id AS id, t.is_sub_ticket AS is_sub_ticket
      FROM ancestors a
      JOIN tickets t ON t.id = a.id
      ORDER BY a.depth ASC
    `, [ticketId]);
    return result.rows.map(r => ({ parentId: r.id, isSubTicket: r.is_sub_ticket }));
  }

  // ── Check if all direct children are closed ─────────────────────────────
  async allChildrenClosed(ticketId) {
    const result = await pool.query(`
      SELECT COUNT(*)::int AS total,
             COUNT(*) FILTER (WHERE status = 'closed')::int AS done
      FROM tickets WHERE parent_ticket_id = $1
    `, [ticketId]);
    const row = result.rows[0];
    return row.total > 0 && row.total === row.done;
  }

  // ── Auto-close a parent ticket when every descendant sub-ticket closes ──
  // Only the root master (is_sub_ticket = false) is auto-closed here.
  // Intermediate sub-tickets are closed by their own assignee, never auto.
  // Returns the updated ticket, or null when not every descendant is closed.
  async closeTicketIfAllChildrenClosed(ticketId, userId) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const owner = await client.query(`
        SELECT is_sub_ticket FROM tickets WHERE id = $1
      `, [ticketId]);
      if (!owner.rows[0] || owner.rows[0].is_sub_ticket) {
        await client.query('ROLLBACK');
        return null;
      }

      const check = await client.query(`
        WITH RECURSIVE descendants AS (
          SELECT id, status FROM tickets WHERE parent_ticket_id = $1
          UNION ALL
          SELECT child.id, child.status FROM tickets child
          JOIN descendants d ON child.parent_ticket_id = d.id
        )
        SELECT COUNT(*)::int AS total,
               COUNT(*) FILTER (WHERE status = 'closed')::int AS done
        FROM descendants
      `, [ticketId]);
      const { total, done } = check.rows[0];
      if (total === 0 || total !== done) {
        await client.query('ROLLBACK');
        return null;
      }

      const row = await client.query(`
        UPDATE tickets SET
          status = 'closed',
          closed_by_id = $2,
          closed_at    = NOW(),
          version = COALESCE(version, 0) + 1
        WHERE id = $1 AND status != 'closed'
        RETURNING *
      `, [ticketId, userId]);
      const ticket = row.rows[0];
      if (!ticket) {
        await client.query('COMMIT');
        return null;
      }

      await client.query('COMMIT');
      return ticket;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  // ── Get the parent_ticket_id for a given ticket ─────────────────────────
  async getParentId(ticketId) {
    const result = await pool.query(`
      SELECT parent_ticket_id FROM tickets WHERE id = $1
    `, [ticketId]);
    return result.rows[0] || null;
  }

  // ── Get the absolute root of a ticket's tree ────────────────────────────
  async getTicketRootId(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE root_finder AS (
        SELECT id, parent_ticket_id FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id FROM tickets t
        JOIN root_finder rf ON t.id = rf.parent_ticket_id
      )
      SELECT id FROM root_finder WHERE parent_ticket_id IS NULL LIMIT 1
    `, [ticketId]);
    return result.rows[0]?.id || ticketId;
  }

  async getTicketRootProjectId(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE root_finder AS (
        SELECT id, parent_ticket_id, project_id FROM tickets WHERE id = $1
        UNION ALL
        SELECT p.id, p.parent_ticket_id, p.project_id FROM tickets p
        JOIN root_finder rf ON p.id = rf.parent_ticket_id
      )
      SELECT project_id FROM root_finder WHERE project_id IS NOT NULL LIMIT 1
    `, [ticketId]);
    return result.rows[0]?.project_id || null;
  }

  // ── Event Outbox ──────────────────────────────────────────────────────

  async insertOutbox({ eventType, ticketId, parentTicketId, payload, version, actingUserId }, client = pool) {
    const enrichedPayload = { ...payload, actingUserId: actingUserId || null };
    await client.query(`
      INSERT INTO event_outbox (event_type, ticket_id, parent_ticket_id, payload, version)
      VALUES ($1, $2, $3, $4, $5)
    `, [eventType, ticketId, parentTicketId || null, JSON.stringify(enrichedPayload), version]);
  }

  async getUnprocessedOutbox(limit = 50) {
    const result = await pool.query(`
      SELECT id, event_type, ticket_id, parent_ticket_id, payload, version, created_at
      FROM event_outbox
      WHERE processed_at IS NULL
      ORDER BY created_at ASC
      LIMIT $1
    `, [limit]);
    return result.rows;
  }

  // Claim a batch atomically. The row locks stay held until commit/rollback,
  // so only one worker can emit notifications for a given outbox event even
  // when PM2/cluster starts several pollers. No extra column is required.
  async claimUnprocessedOutbox(limit = 50) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const result = await client.query(`
        SELECT id, event_type, ticket_id, parent_ticket_id, payload, version, created_at
        FROM event_outbox
        WHERE processed_at IS NULL
        ORDER BY created_at ASC
        LIMIT $1
        FOR UPDATE SKIP LOCKED
      `, [limit]);
      return { client, rows: result.rows };
    } catch (err) {
      try { await client.query('ROLLBACK'); } catch (_) {}
      client.release();
      throw err;
    }
  }

  async commitOutbox(client) {
    if (!client) return;
    await client.query('COMMIT');
  }

  async rollbackOutbox(client) {
    if (!client) return;
    try { await client.query('ROLLBACK'); } catch (_) {}
  }

  async markOutboxProcessed(ids, client = pool) {
    if (!ids.length) return;
    await client.query(`
      UPDATE event_outbox SET processed_at = now()
      WHERE id = ANY($1::bigint[])
    `, [ids]);
  }

  async getTicketVersion(ticketId) {
    const result = await pool.query(`SELECT version FROM tickets WHERE id = $1`, [ticketId]);
    return result.rows[0]?.version || 1;
  }

  async getTicketTreeDeptIds(ticketId) {
    const result = await pool.query(`
      WITH RECURSIVE root_finder AS (
        SELECT id, parent_ticket_id
        FROM tickets WHERE id = $1
        UNION ALL
        SELECT t.id, t.parent_ticket_id
        FROM tickets t
        JOIN root_finder rf ON rf.parent_ticket_id = t.id
      ),
      root AS (
        SELECT id FROM root_finder WHERE parent_ticket_id IS NULL LIMIT 1
      ),
      all_tree_tickets AS (
        SELECT id FROM tickets WHERE id = (SELECT id FROM root)
        UNION ALL
        SELECT t.id FROM tickets t
        JOIN all_tree_tickets att ON att.id = t.parent_ticket_id
      )
      SELECT DISTINCT dept_id FROM (
        SELECT created_by_dept AS dept_id FROM tickets WHERE id IN (SELECT id FROM all_tree_tickets) AND created_by_dept IS NOT NULL
        UNION
        SELECT assigned_dept_id AS dept_id FROM tickets WHERE id IN (SELECT id FROM all_tree_tickets) AND assigned_dept_id IS NOT NULL
        UNION
        SELECT std.department_id AS dept_id FROM sub_ticket_departments std WHERE std.ticket_id IN (SELECT id FROM all_tree_tickets)
      ) sub
    `, [ticketId]);
    return result.rows.map(r => r.dept_id);
  }

  // ── Ticket Disputes ──────────────────────────────────────────────────────
  async getDisputeByTicket(ticketId) {
    const result = await pool.query(`
      SELECT d.*,
        ru.name AS raised_by_name,
        rv.name AS assigned_reviewer_name,
        t.title AS ticket_title,
        COALESCE(t.ticket_number, '') AS ticket_number,
        t.status AS ticket_status
      FROM ticket_disputes d
      JOIN tickets t  ON t.id = d.ticket_id
      JOIN users  ru ON ru.id = d.raised_by_id
      LEFT JOIN users rv ON rv.id = d.assigned_reviewer_id
      WHERE d.ticket_id = $1
    `, [ticketId]);
    if (!result.rows[0]) return null;
    const dispute = result.rows[0];
    dispute.timeline = await this.getDisputeActivities(dispute.id);
    return dispute;
  }

  async getDisputeById(disputeId) {
    const result = await pool.query(`
      SELECT d.*,
        ru.name AS raised_by_name,
        rv.name AS assigned_reviewer_name,
        t.title AS ticket_title,
        COALESCE(t.ticket_number, '') AS ticket_number,
        t.status AS ticket_status
      FROM ticket_disputes d
      JOIN tickets t  ON t.id = d.ticket_id
      JOIN users  ru ON ru.id = d.raised_by_id
      LEFT JOIN users rv ON rv.id = d.assigned_reviewer_id
      WHERE d.id = $1
    `, [disputeId]);
    if (!result.rows[0]) return null;
    const dispute = result.rows[0];
    dispute.timeline = await this.getDisputeActivities(dispute.id);
    return dispute;
  }

  async getDisputeActivities(disputeId) {
    const result = await pool.query(`
      SELECT id, action, actor_id, actor_name, note, created_at
      FROM dispute_activities
      WHERE dispute_id = $1
      ORDER BY created_at DESC
    `, [disputeId]);
    return result.rows;
  }

  async createDispute({ ticketId, raisedById, reason, description }) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const result = await client.query(`
        INSERT INTO ticket_disputes (ticket_id, raised_by_id, reason, description)
        VALUES ($1, $2, $3, $4) RETURNING *
      `, [ticketId, raisedById, reason, description]);
      const dispute = result.rows[0];
      const actor = await this.getUserById(raisedById);
      await this.addDisputeActivity(
        dispute.id, 'raised', raisedById, actor?.name || '', description, client
      );
      await client.query('COMMIT');
      return await this.getDisputeById(dispute.id);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async addDisputeActivity(disputeId, action, actorId, actorName, note, client = pool) {
    await client.query(`
      INSERT INTO dispute_activities (dispute_id, action, actor_id, actor_name, note)
      VALUES ($1, $2, $3, $4, $5)
    `, [disputeId, action, actorId, actorName, note]);
  }

  async updateDispute(disputeId, { status, assignedReviewerId, resolutionNotes }) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const updates = [];
      const params = [];
      if (status !== undefined) {
        params.push(status);
        updates.push(`status = $${params.length}::text`);
        updates.push(`resolved_at = CASE WHEN $${params.length}::text IN ('resolved','rejected','escalated','withdrawn') THEN now() ELSE resolved_at END`);
      }
      if (assignedReviewerId !== undefined) {
        params.push(assignedReviewerId);
        updates.push(`assigned_reviewer_id = $${params.length}`);
      }
      if (resolutionNotes !== undefined) {
        params.push(resolutionNotes);
        updates.push(`resolution_notes = $${params.length}`);
      }
      updates.push('updated_at = now()');
      params.push(disputeId);
      const result = await client.query(`
        UPDATE ticket_disputes SET ${updates.join(', ')}
        WHERE id = $${params.length} RETURNING *
      `, params);
      await client.query('COMMIT');
      return result.rows[0] || null;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async listDisputes(user) {
    const isAdmin = ['ceo', 'developer'].includes(user.role);
    const result = await pool.query(`
      SELECT * FROM (
        -- Review-workflow disputes (ticket_disputes rows)
        SELECT
          d.id::bigint AS id,
          d.ticket_id,
          t.title AS ticket_title,
          COALESCE(t.ticket_number, '') AS ticket_number,
          t.status AS ticket_status,
          d.raised_by_id,
          ru.name AS raised_by_name,
          d.reason,
          d.description,
          d.status,
          d.assigned_reviewer_id,
          rv.name AS assigned_reviewer_name,
          d.resolution_notes,
          d.created_at,
          d.updated_at,
          d.resolved_at
        FROM ticket_disputes d
        JOIN tickets t ON t.id = d.ticket_id
        JOIN users ru ON ru.id = d.raised_by_id
        LEFT JOIN users rv ON rv.id = d.assigned_reviewer_id
        LEFT JOIN departments td ON td.id = t.assigned_dept_id
        WHERE (td.company_id = $1 OR td.is_shared = TRUE)
          AND (
            $2::boolean
            OR t.assigned_dept_id = $3
            OR t.created_by_dept = $3
            OR t.created_by_id = $4
            OR t.assigned_to_id = $4
            OR d.raised_by_id = $4
          )

        UNION ALL

        -- Manager "Dispute & Close" (gavel flow): tickets closed by a manager
        -- with a 'disputed' log but no ticket_disputes row.
        SELECT
          (-t.id)::bigint AS id,
          t.id AS ticket_id,
          t.title AS ticket_title,
          COALESCE(t.ticket_number, '') AS ticket_number,
          t.status AS ticket_status,
          COALESCE(l.acted_by_id, 0) AS raised_by_id,
          COALESCE(m.name, 'Manager') AS raised_by_name,
          'other' AS reason,
          COALESCE(l.note, 'Ticket was disputed and closed by a manager.') AS description,
          'disputed' AS status,
          NULL::bigint AS assigned_reviewer_id,
          NULL AS assigned_reviewer_name,
          NULL AS resolution_notes,
          l.created_at AS created_at,
          l.created_at AS updated_at,
          NULL::timestamptz AS resolved_at
        FROM tickets t
        JOIN ticket_logs l ON l.ticket_id = t.id AND l.action = 'disputed'
        LEFT JOIN users m ON m.id = l.acted_by_id
        LEFT JOIN departments td ON td.id = t.assigned_dept_id
        WHERE NOT EXISTS (
          SELECT 1 FROM ticket_disputes dd WHERE dd.ticket_id = t.id
        )
          AND t.project_id IS NULL
          AND (td.company_id = $1 OR td.is_shared = TRUE)
          AND (
            $2::boolean
            OR t.assigned_dept_id = $3
            OR t.created_by_dept = $3
            OR t.created_by_id = $4
            OR t.assigned_to_id = $4
            OR l.acted_by_id = $4
          )
      ) all_disputes
      ORDER BY created_at DESC
      LIMIT 100
    `, [user.company_id, isAdmin, user.department_id, user.id]);
    return result.rows;
  }
}

module.exports = new TicketRepository();
