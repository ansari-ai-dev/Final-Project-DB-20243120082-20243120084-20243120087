# Smart Campus demo app (Phase 6B)

Owner: Ali. A small web app for the student view: login, dashboard, course search with enroll, timetable and balance.

## Run it from a fresh clone (Windows)
Requirements: MySQL Server 8.0 and Python 3.11.

1. Clone the repository and open a terminal in the project folder.
2. Install the packages: `py -3.11 -m pip install -r requirements.txt`
3. Start the MySQL client as root from the project folder:
   `"C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -u root -p`
4. At the `mysql>` prompt, run these files in this order, one at a time (02_data.sql takes a few minutes):
   - `source sql/01_schema.sql;`
   - `source sql/02_data.sql;`
   - `source sql/05_procedures.sql;`
   - `source sql/06_triggers.sql;`
   - `source sql/08_security.sql;`
   - `source sql/08b_app_views.sql;`  (run it after 08_security.sql: it adds the view the course page needs and gives it to the student role)
   - `exit;`
5. Start the app: `py -3.11 app/app.py`
6. Open http://127.0.0.1:8000 and log in as `student_test`. The test passwords are in `sql/08_security.sql` (local test server only).

## Settings (optional, environment variables or a `.env` file)
`DB_HOST`, `DB_PORT`, `DB_NAME` (default `smart_campus`), `APP_HOST`, `APP_PORT` (default 8000) and
`MAX_CREDITS` (default 25, the limit in BR-10). It should match the limit inside `sp_enroll_student`.

## What it shows
Login with a real MySQL account, so the roles from `sql/08_security.sql` decide what is visible. Dashboard cards and a
grades chart, a course page with search, seats taken against capacity and an Enroll button, a weekly timetable, and a
balance page with an overdue flag. Only the student role has screens.

## Security choices
Enrollment goes through `sp_my_enroll`, which enrolls only the logged-in student. Every query uses parameters, all output
is HTML-escaped, forms carry a session token, the cookie is HttpOnly and SameSite=Strict, the server listens on
127.0.0.1 only, sessions end after 20 idle minutes, and five failed logins pause login for 30 seconds.
No password is stored in the code or the repository.
