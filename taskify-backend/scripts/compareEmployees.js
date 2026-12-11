/**
 * Compare the HR employee list (Excel) against the users table.
 *
 *   node scripts/compareEmployees.js "C:\path\to\Employee List.xlsx" [output.xlsx]
 *
 * Matching is by employee `code` only. The report contains new employees,
 * designation / department / email / name changes, and app users missing
 * from the Excel file (split by company).
 *
 * Read-only: nothing is written to the database.
 */
const path = require('path');
const xlsx = require('xlsx');
const pool = require('../database/db');

const INPUT = process.argv[2];
if (!INPUT) {
  console.error('Usage: node scripts/compareEmployees.js "<excel file>" [output.xlsx]');
  process.exit(1);
}

const stamp = new Date().toISOString().slice(0, 10);
const OUTPUT =
  process.argv[3] ||
  path.join(path.dirname(path.resolve(INPUT)), `Employee-Diff-Report-${stamp}.xlsx`);

const norm = (v) => String(v ?? '').replace(/\s+/g, ' ').trim();
const normCode = (v) => norm(v).replace(/\.0$/, '');
const normText = (v) => norm(v).toLowerCase();
const normDept = (v) =>
  normText(v).replace(/\[[^\]]*\]/g, '').replace(/[^a-z0-9 ]/g, ' ').replace(/\s+/g, ' ').trim();

const addSheet = (wb, name, rows) => {
  xlsx.utils.book_append_sheet(
    wb,
    xlsx.utils.json_to_sheet(rows.length ? rows : [{ Info: 'none' }]),
    name
  );
};

/** Find the header row (the one containing a "Code" column) and map columns. */
function readExcel(file) {
  const wb = xlsx.readFile(file);
  const sheet = wb.Sheets[wb.SheetNames[0]];
  const raw = xlsx.utils.sheet_to_json(sheet, { header: 1, blankrows: false, defval: '' });

  const headerIdx = raw.findIndex((r) =>
    r.some((c) => norm(c).toLowerCase() === 'code')
  );
  if (headerIdx < 0) throw new Error('No "Code" column found in the Excel file');

  const header = raw[headerIdx].map((h) => norm(h));
  const col = (name) => header.findIndex((h) => h.toLowerCase() === name.toLowerCase());
  const C = {
    code: col('Code'), name: col('Name'), designation: col('Designation'),
    department: col('Department'), subDept: col('Sub Dept'), reportTo: col('Report To'),
    group: col('Group'), email: col('Email/Username'), gender: col('Gender'),
    cnic: col('CNIC No/Emirates ID'),
  };

  return raw
    .slice(headerIdx + 1)
    .filter((r) => C.code >= 0 && norm(r[C.code]) !== '')
    .map((r) => ({
      code: normCode(r[C.code]),
      name: norm(r[C.name]),
      designation: norm(r[C.designation]),
      department: norm(r[C.department]),
      subDept: norm(r[C.subDept]),
      reportTo: norm(r[C.reportTo]),
      group: norm(r[C.group]),
      email: norm(r[C.email]).toLowerCase(),
      gender: norm(r[C.gender]),
      cnic: norm(r[C.cnic]),
    }));
}

(async () => {
  try {
    const excel = readExcel(INPUT);

    const db = (
      await pool.query(`
        SELECT u.id, u.code, u.name, u.email, u.designation,
               u.department_id, d.name AS department_name,
               u.company_id, c.name AS company_name, u.is_active
          FROM users u
          LEFT JOIN departments d ON d.id = u.department_id
          LEFT JOIN companies c ON c.id = u.company_id
         ORDER BY u.id
      `)
    ).rows;

    const byCode = new Map(db.filter((u) => u.code).map((u) => [normCode(u.code), u]));
    const excelCodes = new Set(excel.map((e) => e.code));

    const matched = [];
    const newEmployees = [];
    for (const e of excel) {
      const u = byCode.get(e.code);
      if (u) matched.push({ e, u });
      else newEmployees.push(e);
    }

    const dbOnly = db.filter((u) => !excelCodes.has(normCode(u.code)));
    const dbOnlyUm = dbOnly.filter((u) => u.company_id === 0);
    const dbOnlyMatrix = dbOnly.filter((u) => u.company_id === 1);

    const designation = [];
    const department = [];
    const email = [];
    const name = [];

    for (const { e, u } of matched) {
      if (normText(e.designation) !== normText(u.designation)) {
        designation.push({
          Code: e.code, Name: e.name,
          'Current designation (app)': norm(u.designation),
          'New designation (Excel)': e.designation,
          'App department': norm(u.department_name), 'DB user id': u.id,
        });
      }
      if (normDept(e.department) !== normDept(u.department_name)) {
        department.push({
          Code: e.code, Name: e.name, Group: e.group,
          'Current department (app)': norm(u.department_name),
          'New department (Excel)': e.department,
          'Sub Dept': e.subDept, 'DB user id': u.id,
        });
      }
      if (e.email && normText(e.email) !== normText(u.email)) {
        email.push({
          Code: e.code, Name: e.name,
          'Current email (app)': norm(u.email),
          'New email (Excel)': e.email, 'DB user id': u.id,
        });
      }
      if (normText(e.name) !== normText(u.name)) {
        name.push({
          Code: e.code, 'Current name (app)': norm(u.name),
          'New name (Excel)': e.name, 'DB user id': u.id,
        });
      }
    }

    // ── Data warnings ──────────────────────────────────────────────
    const warnings = [];
    const validEmail = /^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/i;

    for (const e of excel) {
      if (!validEmail.test(e.email) || /\.@/.test(e.email)) {
        warnings.push({
          Code: e.code, Name: e.name, Type: 'Invalid email format', Detail: e.email,
          'Suggested fix': e.email.replace(/\.@/, '@'),
        });
      }
    }

    const emailOwner = new Map(db.map((u) => [normText(u.email), u]));
    for (const e of newEmployees) {
      const owner = emailOwner.get(normText(e.email));
      if (owner) {
        warnings.push({
          Code: e.code, Name: e.name, Type: 'Email already used by existing user',
          Detail: `${e.email} -> ${norm(owner.code)} ${owner.name}`,
          'Suggested fix': 'Confirm the email before creating this user',
        });
      }
    }

    const names = {};
    for (const e of excel) (names[normText(e.name)] = names[normText(e.name)] || []).push(e.code);
    for (const [n, codes] of Object.entries(names)) {
      if (codes.length > 1) {
        warnings.push({
          Code: codes.join(', '), Name: n, Type: 'Duplicate name in Excel',
          Detail: 'Different employees share this name',
          'Suggested fix': 'Match by code, not name',
        });
      }
    }

    const dbDeptNorm = new Set(
      (await pool.query('SELECT name FROM departments')).rows.map((r) => normDept(r.name))
    );
    for (const e of excel) {
      if (!dbDeptNorm.has(normDept(e.department))) {
        warnings.push({
          Code: '-', Name: e.name, Type: 'Department not found in app',
          Detail: e.department, 'Suggested fix': 'Rename existing department or create it',
        });
      }
    }

    // ── Workbook ───────────────────────────────────────────────────
    const wb = xlsx.utils.book_new();

    xlsx.utils.book_append_sheet(
      wb,
      xlsx.utils.aoa_to_sheet([
        ['Employee Comparison Report', ''],
        ['Source', path.resolve(INPUT)],
        ['Generated', new Date().toISOString().slice(0, 19).replace('T', ' ')],
        ['Matching', 'Employee code only'],
        ['', ''],
        ['Excel employees', excel.length],
        ['Matched', matched.length],
        ['New employees (not in app)', newEmployees.length],
        ['Designation changes', designation.length],
        ['Department changes', department.length],
        ['Email changes', email.length],
        ['Name changes', name.length],
        ['App users not in Excel (UM Enterprises)', dbOnlyUm.length],
        ['App users not in Excel (Matrix Pharma)', dbOnlyMatrix.length],
        ['Data warnings', warnings.length],
      ]),
      'Summary'
    );

    addSheet(wb, 'New Employees', newEmployees.map((e) => ({
      Code: e.code, Name: e.name, Designation: e.designation,
      Department: e.department, 'Sub Dept': e.subDept, 'Report To': e.reportTo,
      Group: e.group, Email: e.email, Gender: e.gender, CNIC: e.cnic,
    })));
    addSheet(wb, 'Designation Changes', designation);
    addSheet(wb, 'Department Changes', department);
    addSheet(wb, 'Email Changes', email);
    addSheet(wb, 'Name Changes', name);
    addSheet(wb, 'Matched', matched.map(({ e, u }) => ({
      Code: e.code, Name: e.name, Designation: e.designation,
      Department: e.department, Email: e.email,
      'DB user id': u.id, 'App designation': norm(u.designation),
      'App department': norm(u.department_name),
    })));
    addSheet(wb, 'App only - UM', dbOnlyUm.map((u) => ({
      Code: norm(u.code), Name: u.name, Designation: norm(u.designation),
      Department: norm(u.department_name), Email: u.email,
      Active: u.is_active, 'DB user id': u.id,
    })));
    addSheet(wb, 'App only - Matrix', dbOnlyMatrix.map((u) => ({
      Code: norm(u.code), Name: u.name, Designation: norm(u.designation),
      Department: norm(u.department_name), Email: u.email,
      Active: u.is_active, 'DB user id': u.id,
    })));
    addSheet(wb, 'Data Warnings', warnings);

    xlsx.writeFile(wb, OUTPUT);

    console.log('Excel employees    :', excel.length);
    console.log('Matched            :', matched.length);
    console.log('New                :', newEmployees.length);
    console.log('Designation changes:', designation.length);
    console.log('Department changes :', department.length);
    console.log('Email changes      :', email.length);
    console.log('Name changes       :', name.length);
    console.log('App-only UM        :', dbOnlyUm.length);
    console.log('App-only Matrix    :', dbOnlyMatrix.length);
    console.log('Warnings           :', warnings.length);
    console.log('\nReport:', path.resolve(OUTPUT));
  } catch (err) {
    console.error('ERROR:', err.message);
    process.exitCode = 1;
  } finally {
    await pool.end();
  }
})();
