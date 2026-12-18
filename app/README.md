# Smart Campus demo app (Phase 6B)

Owner: Ali. A small web app for the student view: login, dashboard, course search with enroll, timetable and balance.

Run:
1. Load the database: sql/01_schema.sql, 02_data.sql, 05_procedures.sql, 06_triggers.sql, 08_security.sql, 08b_app_views.sql.
2. py -3.11 -m pip install -r requirements.txt
3. py -3.11 app/app.py
4. Open http://127.0.0.1:8000 and log in as student_test (test password in sql/08_security.sql).

Security: login uses real MySQL accounts, enrollment calls sp_my_enroll, all queries are parameterized,
output is HTML-escaped, forms carry a session token, and no password is stored in the code.
