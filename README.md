# Smart Campus Management System

Course: Database Design and Domestic Database Systems (YN3012140107), Fall 2026, Yunnan University. Teacher: Ahmed Zahir.

One MySQL 8 database for a university: students, teachers, courses and sections, timetable, enrollment, attendance, grades with an audit trail, tuition invoices and payments. The database itself enforces the campus rules (seat limits, prerequisites, credit limit, overdue invoices, valid scores and payments).

## Team

| Member | Student number | Major | Part |
|---|---|---|---|
| Ansari Mohammad Esa | 20243120082 | Artificial Intelligence | Requirements, physical implementation, mock data, verification, integration |
| Askary Baqir | 20243120084 | Software Engineering | Queries, procedure and trigger, index comparison, transactions, concurrency, recovery |
| Haidari Ali Hussain | 20243120087 | Software Engineering | Conceptual and logical design, security, demo application |

## Branches

| Branch | Member |
|---|---|
| ANSARI082 | Ansari Mohammad Esa |
| BAQIR084 | Askary Baqir |
| HAIDARI087 | Haidari Ali Hussain |
| main | merged result (submission) |

## Folders

| Folder | Content |
|---|---|
| docs/ | Requirements, design, physical design, ER diagrams |
| sql/ | Numbered SQL scripts |
| app/ | Demo application (optional part) |
| scripts/ | Python scripts: data generation, constraint tests, concurrency, index benchmark, injection demo |
| screenshots/ | Evidence, one folder per phase |
| reports/ | One individual report per student |
| presentation/ | Slides |

## Requirements

MySQL Server 8.0, Python 3.11, and for the demo app `pip install -r requirements.txt`.

## Rebuild the whole database (one command)

From the `sql` folder, with the mysql command-line client (SOURCE does not work in Workbench):

```
cd sql
mysql -u root -p --default-character-set=utf8mb4 -e "SOURCE run_all.sql"
mysql -u root -p --default-character-set=utf8mb4 smart_campus -e "SOURCE 08b_app_views.sql"
```

`run_all.sql` drops and recreates the database `smart_campus` and loads schema, data (about 220,000 rows), indexes, procedures, triggers and security. `08b_app_views.sql` is only needed for the demo app.

## Verify

```
mysql -u root -p --default-character-set=utf8mb4 smart_campus -e "SOURCE 12_data_checks.sql"
cd ..
py scripts/test_constraints.py
```

Expected: 13 audit queries with 0 violations, and "40 of 40 tests passed".

## Demo, concurrency, recovery

| Script | Shows |
|---|---|
| sql/12_demo_procedure_trigger.sql | enrollment procedure and grade audit trigger |
| scripts/concurrency_demo.py | last-seat race (41 versus 40), dirty read, deadlock |
| sql/07_transactions.sql | commit and rollback of a payment |
| sql/10_concurrency.sql, sql/11_recovery.sql | isolation levels, backup and recovery |
| sql/09_index_test.sql, scripts/bench_index.py | index comparison |
| scripts/injection_demo.py | SQL injection versus parameterized query |

## Security

Five roles (role_student, role_teacher, role_registrar, role_finance, role_admin) with test accounts student_test, teacher_test, registrar_test, finance_test and admin_test. The demo password is documented in sql/08_security.sql. All seeded data is invented.

## Demo application

See app/README.md. Start with `py -3.11 app/app.py`, open http://127.0.0.1:8000 and log in as student_test.
