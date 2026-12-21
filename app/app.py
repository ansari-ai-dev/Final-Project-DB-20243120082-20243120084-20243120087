"""Smart Campus demo app (Phase 6B). Owner: Ali.

Student view: login, dashboard, course search and enroll, timetable, balance.
Standard library plus mysql-connector-python only. Run:  py -3.11 app/app.py
"""
import html
import os
import re
import secrets
import sys
import threading
import time
from datetime import date
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

try:
    import mysql.connector
except ImportError:
    sys.exit("Missing package. Run: py -3.11 -m pip install -r requirements.txt")

try:
    from dotenv import load_dotenv
    load_dotenv()
    load_dotenv(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".env"))
except ImportError:
    pass

DB_HOST = os.getenv("DB_HOST", "127.0.0.1")
DB_PORT = int(os.getenv("DB_PORT", "3306"))
DB_NAME = os.getenv("DB_NAME", "smart_campus")
APP_HOST = os.getenv("APP_HOST", "127.0.0.1")
APP_PORT = int(os.getenv("APP_PORT", "8000"))
MAX_CREDITS = int(os.getenv("MAX_CREDITS", "25"))
IDLE_SECONDS = 20 * 60
MAX_FAILS, LOCK_SECONDS = 5, 30

SESSIONS = {}
SESSIONS_LOCK = threading.Lock()
LOGIN_STATE = {"fails": 0, "locked_until": 0.0}


def esc(value):
    return html.escape("" if value is None else str(value), quote=True)


# ---------------------------------------------------------------- database
def run(sess, sql, params=()):
    """Run one parameterized query on the session's own connection."""
    with sess["lock"]:
        cur = sess["conn"].cursor(dictionary=True)
        try:
            cur.execute(sql, params)
            return cur.fetchall()
        finally:
            cur.close()


def like_pattern(text):
    text = text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return "%" + text + "%"


def open_session(user, password):
    conn = mysql.connector.connect(host=DB_HOST, port=DB_PORT, user=user, password=password,
                                   database=DB_NAME, connection_timeout=5)
    conn.autocommit = True  # see fresh data on every page
    sess = {"conn": conn, "lock": threading.Lock(), "user": user, "csrf": secrets.token_hex(16),
            "last": time.time(), "flash": None}
    row = run(sess, "SELECT CURRENT_ROLE() AS r")[0]["r"] or ""
    found = re.search(r"`([^`]+)`", row)
    sess["role"] = found.group(1) if found else "none"
    return sess


def close_session(sess):
    try:
        sess["conn"].close()
    except Exception:
        pass


def sweep_sessions():
    now = time.time()
    with SESSIONS_LOCK:
        for token in [t for t, s in SESSIONS.items() if now - s["last"] > IDLE_SECONDS]:
            close_session(SESSIONS.pop(token))


# ------------------------------------------------------------------- pages
CSS = """
*{box-sizing:border-box}body{margin:0;font-family:Segoe UI,Arial,sans-serif;background:#f1f4f9;color:#1d2433}
.side{position:fixed;top:0;bottom:0;left:0;width:220px;background:#16213e;color:#dfe6f5;padding:20px 14px}
.side h1{font-size:17px;margin:0 0 22px;color:#fff}.side a{display:block;padding:10px 12px;margin:3px 0;border-radius:8px;
color:#dfe6f5;text-decoration:none;font-size:14px}.side a.on,.side a:hover{background:#2a3a66;color:#fff}
.who{position:absolute;bottom:18px;left:14px;right:14px;font-size:12px;color:#aab6d3}
.who button{margin-top:8px;width:100%}.main{margin-left:220px;padding:26px 30px;max-width:1100px}
h2{margin:0 0 4px}.sub{color:#5b6680;margin:0 0 18px;font-size:14px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(190px,1fr));gap:14px;margin-bottom:20px}
.card{background:#fff;border-radius:12px;padding:16px;box-shadow:0 1px 4px rgba(20,30,60,.08)}
.card .k{font-size:12px;color:#5b6680;text-transform:uppercase;letter-spacing:.04em}
.card .v{font-size:26px;font-weight:600;margin-top:6px}.card .n{font-size:12px;color:#6b7690;margin-top:4px}
.panel{background:#fff;border-radius:12px;padding:18px;box-shadow:0 1px 4px rgba(20,30,60,.08);margin-bottom:20px;overflow-x:auto}
table{border-collapse:collapse;width:100%;font-size:14px}th,td{text-align:left;padding:8px 10px;border-bottom:1px solid #e6eaf2}
th{font-size:12px;color:#5b6680;text-transform:uppercase}.bar{background:#e6eaf2;border-radius:6px;height:10px;min-width:90px}
.bar span{display:block;height:100%;border-radius:6px;background:#3b6ef5}.bar.warn span{background:#e08a1e}.bar.bad span{background:#d64545}
.row{display:flex;align-items:center;gap:10px;margin:7px 0;font-size:13px}.row .lab{width:90px;color:#46506a}.row .bar{flex:1}
.row .num{width:64px;text-align:right}.flash{padding:11px 14px;border-radius:8px;margin-bottom:16px;font-size:14px}
.flash.ok{background:#e3f6ea;color:#17613a}.flash.bad{background:#fdeaea;color:#8a2323}.flash.info{background:#e7eefc;color:#25408a}
button{background:#3b6ef5;color:#fff;border:0;border-radius:7px;padding:7px 14px;cursor:pointer;font-size:13px}
button:disabled{background:#b7c0d6;cursor:not-allowed}input[type=text],input[type=password]{padding:8px 10px;border:1px solid #c9d1e3;
border-radius:7px;font-size:14px;width:100%}.search{display:flex;gap:10px;margin-bottom:14px}.search input{max-width:340px}
.tag{display:inline-block;padding:2px 8px;border-radius:10px;font-size:12px}.tag.ok{background:#e3f6ea;color:#17613a}
.tag.bad{background:#fdeaea;color:#8a2323}.login{max-width:360px;margin:12vh auto;background:#fff;padding:28px;border-radius:14px;
box-shadow:0 2px 10px rgba(20,30,60,.12)}.login label{display:block;font-size:13px;margin:12px 0 4px}.login button{width:100%;margin-top:18px;padding:10px}
.cell{background:#eaf0ff;border-radius:6px;padding:3px 6px;font-size:12px}td.t{vertical-align:top;min-width:96px}
"""

NAV = [("/", "Dashboard"), ("/courses", "Courses"), ("/timetable", "Timetable"), ("/balance", "Balance")]


def layout(sess, title, active, body):
    nav = "".join('<a class="%s" href="%s">%s</a>' % ("on" if href == active else "", href, label)
                  for href, label in NAV)
    flash = ""
    if sess.get("flash"):
        kind, text = sess["flash"]
        sess["flash"] = None
        flash = '<div class="flash %s">%s</div>' % (esc(kind), esc(text))
    return ("<!doctype html><html lang='en'><head><meta charset='utf-8'><title>%s - Smart Campus</title>"
            "<meta name='viewport' content='width=device-width,initial-scale=1'><style>%s</style></head><body>"
            "<div class='side'><h1>Smart Campus</h1>%s<div class='who'>Signed in as<br><b>%s</b>"
            "<form method='post' action='/logout'><input type='hidden' name='csrf' value='%s'>"
            "<button type='submit'>Log out</button></form></div></div><div class='main'>%s%s</div></body></html>"
            ) % (esc(title), CSS, nav, esc(sess["user"]), esc(sess["csrf"]), flash, body)


def login_page(message=""):
    note = '<div class="flash bad">%s</div>' % esc(message) if message else ""
    return ("<!doctype html><html lang='en'><head><meta charset='utf-8'><title>Log in - Smart Campus</title>"
            "<meta name='viewport' content='width=device-width,initial-scale=1'><style>%s</style></head><body>"
            "<form class='login' method='post' action='/login'><h2>Smart Campus</h2>"
            "<p class='sub'>Log in with your database account.</p>%s"
            "<label for='u'>User name</label><input id='u' type='text' name='user' maxlength='32' autocomplete='username' required>"
            "<label for='p'>Password</label><input id='p' type='password' name='password' maxlength='128' autocomplete='current-password' required>"
            "<button type='submit'>Log in</button></form></body></html>") % (CSS, note)


def bar(value, total, cls=""):
    pct = 0 if not total else max(0, min(100, float(value) * 100.0 / float(total)))
    return '<div class="bar %s"><span style="width:%.0f%%"></span></div>' % (cls, pct)


def card(key, value, note=""):
    return '<div class="card"><div class="k">%s</div><div class="v">%s</div><div class="n">%s</div></div>' % (
        esc(key), esc(value), esc(note))


def latest_semester(sess):
    rows = run(sess, "SELECT semester, registration_open, reg_start, reg_end FROM v_open_sections LIMIT 1")
    return rows[0] if rows else None


def active_credits(sess, semester):
    rows = run(sess, "SELECT COALESCE(SUM(credits),0) AS c, COUNT(*) AS n FROM v_my_grades "
                     "WHERE status = 'active' AND semester = %s", (semester,))
    return int(rows[0]["c"]), int(rows[0]["n"])


def page_dashboard(sess):
    profile = run(sess, "SELECT name, student_no, department_name FROM v_my_profile")
    me = profile[0] if profile else {"name": "student", "student_no": "", "department_name": ""}
    sem = latest_semester(sess)
    sem_name = sem["semester"] if sem else ""
    credits, courses = active_credits(sess, sem_name)
    owed = run(sess, "SELECT COALESCE(SUM(balance),0) AS b FROM v_my_invoices")[0]["b"]
    marks = {r["mark"]: int(r["n"]) for r in run(sess, "SELECT mark, COUNT(*) AS n FROM v_my_attendance GROUP BY mark")}
    total = sum(marks.values())
    rate = ("%.0f%%" % ((marks.get("present", 0) + marks.get("late", 0)) * 100.0 / total)) if total else "n/a"
    grades = run(sess, "SELECT course_code, semester, final_score FROM v_my_grades "
                       "WHERE final_score IS NOT NULL ORDER BY semester DESC, course_code LIMIT 8")
    chart = "".join('<div class="row"><span class="lab">%s</span>%s<span class="num">%s</span></div>' % (
        esc(g["course_code"]), bar(g["final_score"], 100, "" if g["final_score"] >= 60 else "bad"),
        esc("%.1f" % float(g["final_score"]))) for g in grades) or "<p class='sub'>No grades yet.</p>"
    reg = ""
    if sem:
        state = "open" if sem["registration_open"] else "closed"
        reg = "Registration for %s is %s (%s to %s)." % (sem_name, state, sem["reg_start"], sem["reg_end"])
    body = ("<h2>Welcome, %s</h2><p class='sub'>%s - %s</p><div class='cards'>%s%s%s%s</div>"
            "<div class='panel'><b>Final scores</b> (pass mark 60)%s</div><p class='sub'>%s</p>") % (
        esc(me["name"]), esc(me["student_no"]), esc(me["department_name"]),
        card("Credits this semester", "%d / %d" % (credits, MAX_CREDITS), sem_name),
        card("Courses enrolled", courses, sem_name),
        card("Balance due", "%.2f CNY" % float(owed), "all invoices"),
        card("Attendance", rate, "present or late"), chart, esc(reg))
    return layout(sess, "Dashboard", "/", body)


def page_courses(sess, query):
    sem = latest_semester(sess)
    sem_name = sem["semester"] if sem else ""
    credits, _ = active_credits(sess, sem_name)
    if query:
        like = like_pattern(query)
        rows = run(sess, "SELECT * FROM v_open_sections WHERE course_code LIKE %s OR title LIKE %s OR teacher_name LIKE %s "
                         "ORDER BY course_code, section_no LIMIT 60", (like, like, like))
    else:
        rows = run(sess, "SELECT * FROM v_open_sections ORDER BY course_code, section_no LIMIT 60")
    lines = []
    for r in rows:
        left = int(r["seats_left"])
        can = bool(r["registration_open"]) and left > 0
        reason = "" if can else ("Registration closed" if not r["registration_open"] else "Section full")
        cls = "bad" if left <= 0 else ("warn" if left <= 5 else "")
        lines.append(
            "<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s<br><small>%d of %d seats taken, %d left</small></td>"
            "<td><form method='post' action='/enroll'><input type='hidden' name='csrf' value='%s'>"
            "<input type='hidden' name='section_id' value='%d'><button type='submit' %s title='%s'>Enroll</button></form></td></tr>" % (
                esc(r["course_code"]), esc(r["title"]), esc(r["credits"]), esc(r["section_no"]), esc(r["teacher_name"]),
                bar(r["seats_taken"], r["capacity"], cls), int(r["seats_taken"]), int(r["capacity"]), left,
                esc(sess["csrf"]), int(r["section_id"]), "" if can else "disabled", esc(reason)))
    table = ("<table><tr><th>Code</th><th>Title</th><th>Credits</th><th>Sec.</th><th>Teacher</th><th>Seats</th><th></th></tr>%s</table>"
             % "".join(lines)) if lines else "<p class='sub'>No sections found.</p>"
    body = ("<h2>Courses</h2><p class='sub'>%s. Credits used: <b>%d of %d</b>. Each section has a seat limit; "
            "the database refuses an enrollment above it.</p><form class='search' method='get' action='/courses'>"
            "<input type='text' name='q' maxlength='50' placeholder='Search by code, title or teacher' value='%s'>"
            "<button type='submit'>Search</button></form><div class='panel'>%s</div>") % (
        esc(sem_name), credits, MAX_CREDITS, esc(query), table)
    return layout(sess, "Courses", "/courses", body)


DAYS = {1: "Mon", 2: "Tue", 3: "Wed", 4: "Thu", 5: "Fri", 6: "Sat", 7: "Sun"}


def page_timetable(sess):
    sem = latest_semester(sess)
    sem_name = sem["semester"] if sem else ""
    rows = run(sess, "SELECT * FROM v_my_timetable WHERE semester = %s", (sem_name,))
    note = ""
    if not rows:
        rows = run(sess, "SELECT * FROM v_my_timetable")
        note = "No active enrollments in %s. Showing every semester." % sem_name
    if not rows:
        return layout(sess, "Timetable", "/timetable", "<h2>Timetable</h2><p class='sub'>No classes to show.</p>")
    cells = {}
    for r in rows:
        for p in range(int(r["start_period"]), int(r["end_period"]) + 1):
            cells.setdefault((int(r["weekday"]), p), []).append("%s %s-%s" % (r["course_code"], r["building"], r["room_no"]))
    days = sorted({d for d, _ in cells} | {1, 2, 3, 4, 5})
    periods = range(min(p for _, p in cells), max(p for _, p in cells) + 1)
    head = "<tr><th>Period</th>%s</tr>" % "".join("<th>%s</th>" % DAYS.get(d, d) for d in days)
    body_rows = "".join("<tr><td>%d</td>%s</tr>" % (p, "".join(
        "<td class='t'>%s</td>" % "".join("<div class='cell'>%s</div>" % esc(x) for x in cells.get((d, p), [])) for d in days))
        for p in periods)
    body = "<h2>Timetable</h2><p class='sub'>%s</p><div class='panel'><table>%s%s</table></div>" % (
        esc(note or sem_name), head, body_rows)
    return layout(sess, "Timetable", "/timetable", body)


def page_balance(sess):
    rows = run(sess, "SELECT * FROM v_my_invoices ORDER BY due_date DESC")
    amount = sum(float(r["amount"]) for r in rows)
    paid = sum(float(r["paid"]) for r in rows)
    lines, today = [], date.today()
    for r in rows:
        late = float(r["balance"]) > 0 and r["due_date"] < today
        lines.append("<tr><td>%s</td><td>%s</td><td>%.2f</td><td>%.2f</td><td>%.2f</td><td>%s</td><td>%s</td></tr>" % (
            esc(r["invoice_id"]), esc(r["semester"]), float(r["amount"]), float(r["paid"]), float(r["balance"]),
            esc(r["due_date"]), "<span class='tag bad'>Overdue</span>" if late
            else ("<span class='tag ok'>Paid</span>" if float(r["balance"]) <= 0 else "Open")))
    chart = "".join('<div class="row"><span class="lab">%s</span>%s<span class="num">%.0f%%</span></div>' % (
        esc(r["semester"]), bar(r["paid"], r["amount"]), (float(r["paid"]) * 100.0 / float(r["amount"])) if float(r["amount"]) else 0)
        for r in rows)
    table = ("<table><tr><th>Invoice</th><th>Semester</th><th>Amount</th><th>Paid</th><th>Balance</th><th>Due</th><th>Status</th></tr>%s</table>"
             % "".join(lines)) if lines else "<p class='sub'>No invoices.</p>"
    body = ("<h2>Balance</h2><p class='sub'>Amounts in CNY. An overdue unpaid invoice blocks enrollment.</p>"
            "<div class='cards'>%s%s%s</div><div class='panel'><b>Paid against amount</b>%s</div><div class='panel'>%s</div>") % (
        card("Total billed", "%.2f" % amount), card("Paid", "%.2f" % paid), card("Balance due", "%.2f" % (amount - paid)),
        chart, table)
    return layout(sess, "Balance", "/balance", body)


def page_other_role(sess):
    body = ("<h2>Staff account</h2><p class='sub'>You are logged in with the role <b>%s</b>. This demo has screens for the "
            "student role only. Test this account in MySQL Workbench.</p>") % esc(sess["role"])
    return layout(sess, "Staff account", "/", body)


# ----------------------------------------------------------------- server
class Handler(BaseHTTPRequestHandler):
    server_version = "SmartCampus"

    def log_message(self, fmt, *args):  # no request details in the console
        pass

    def send(self, code, text, extra=None):
        data = text.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'")
        for k, v in (extra or []):
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def redirect(self, where, extra=None):
        self.send_response(303)
        self.send_header("Location", where)
        self.send_header("Content-Length", "0")
        for k, v in (extra or []):
            self.send_header(k, v)
        self.end_headers()

    def session(self):
        sweep_sessions()
        jar = SimpleCookie(self.headers.get("Cookie", ""))
        token = jar["sid"].value if "sid" in jar else ""
        with SESSIONS_LOCK:
            sess = SESSIONS.get(token)
        if sess:
            sess["last"] = time.time()
        return token, sess

    def form(self):
        length = min(int(self.headers.get("Content-Length") or 0), 4096)
        return {k: v[0] for k, v in parse_qs(self.rfile.read(length).decode("utf-8", "replace")).items()}

    def do_GET(self):
        url = urlparse(self.path)
        _, sess = self.session()
        if not sess:
            return self.send(200, login_page()) if url.path in ("/", "/login") else self.redirect("/login")
        try:
            if sess["role"] != "role_student":
                return self.send(200, page_other_role(sess))
            if url.path == "/":
                return self.send(200, page_dashboard(sess))
            if url.path == "/courses":
                q = (parse_qs(url.query).get("q", [""])[0]).strip()[:50]
                return self.send(200, page_courses(sess, q))
            if url.path == "/timetable":
                return self.send(200, page_timetable(sess))
            if url.path == "/balance":
                return self.send(200, page_balance(sess))
            return self.send(404, layout(sess, "Not found", "", "<h2>Page not found</h2>"))
        except mysql.connector.Error as err:
            return self.send(500, layout(sess, "Error", "", "<h2>Database error</h2><p>%s</p>" % esc(getattr(err, "msg", err))))

    def do_POST(self):
        url = urlparse(self.path)
        data = self.form()
        token, sess = self.session()
        if url.path == "/login":
            return self.login(data)
        if not sess or not secrets.compare_digest(data.get("csrf", ""), sess["csrf"]):
            return self.send(403, login_page("Session expired. Please log in again."))
        if url.path == "/logout":
            with SESSIONS_LOCK:
                SESSIONS.pop(token, None)
            close_session(sess)
            return self.redirect("/login", [("Set-Cookie", "sid=; Max-Age=0; Path=/; HttpOnly; SameSite=Strict")])
        if url.path == "/enroll" and sess["role"] == "role_student":
            return self.enroll(sess, data)
        return self.send(404, layout(sess, "Not found", "", "<h2>Page not found</h2>"))

    def login(self, data):
        now = time.time()
        if now < LOGIN_STATE["locked_until"]:
            return self.send(429, login_page("Too many failed attempts. Wait 30 seconds."))
        user, password = data.get("user", "")[:32], data.get("password", "")[:128]
        try:
            sess = open_session(user, password)
        except mysql.connector.Error:
            LOGIN_STATE["fails"] += 1
            if LOGIN_STATE["fails"] >= MAX_FAILS:
                LOGIN_STATE.update(fails=0, locked_until=now + LOCK_SECONDS)
            return self.send(401, login_page("Login failed. Check the user name and password."))
        LOGIN_STATE["fails"] = 0
        token = secrets.token_urlsafe(32)
        with SESSIONS_LOCK:
            SESSIONS[token] = sess
        self.redirect("/", [("Set-Cookie", "sid=%s; Path=/; HttpOnly; SameSite=Strict" % token)])

    def enroll(self, sess, data):
        try:
            section_id = int(data.get("section_id", ""))
        except ValueError:
            sess["flash"] = ("bad", "Invalid section.")
            return self.redirect("/courses")
        try:
            with sess["lock"]:
                cur = sess["conn"].cursor(dictionary=True)
                try:
                    cur.execute("CALL sp_my_enroll(%s, @status, @message)", (section_id,))
                    if getattr(cur, "with_rows", False):
                        cur.fetchall()
                    while cur.nextset():
                        pass
                    cur.execute("SELECT @status AS s, @message AS m")
                    result = cur.fetchall()[0]
                finally:
                    cur.close()
            ok = (result["s"] or "").upper() not in ("REJECTED", "ERROR", "FAILED", "")
            sess["flash"] = ("ok" if ok else "bad", "%s: %s" % (result["s"], result["m"]))
        except mysql.connector.Error as err:
            sess["flash"] = ("bad", getattr(err, "msg", str(err)))
        self.redirect("/courses")


def main():
    server = ThreadingHTTPServer((APP_HOST, APP_PORT), Handler)
    print("Smart Campus demo app: http://%s:%d  (Ctrl+C to stop)" % (APP_HOST, APP_PORT))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        for sess in list(SESSIONS.values()):
            close_session(sess)


if __name__ == "__main__":
    main()