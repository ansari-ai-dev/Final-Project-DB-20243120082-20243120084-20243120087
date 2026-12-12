#!/usr/bin/env python3
"""Generate sql/02_data.sql: deterministic mock data for the Smart Campus database.

Run from the repository root:   python scripts/generate_data.py
Standard library only. The same Python version and seed give an identical file.

All data is invented. Names are random combinations; e-mail addresses use the reserved
domain campus.example. The data is built so that every business rule in
docs/01_requirements.md already holds (sql/12_data_checks.sql audits this).
"""
import hashlib
import os
import random
import sys
from datetime import date, datetime, timedelta

SEED = 20261208
TODAY = date(2026, 12, 8)             # "now" inside the mock data
DEMO_PASSWORD = "Demo#2026"           # demo only; every seeded account stores a salted PBKDF2 hash of it
PBKDF2_ITER = 100_000
TUITION_PER_CREDIT = 700              # CNY
rng = random.Random(SEED)

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "sql", "02_data.sql")

# ------------------------------------------------------------------ reference data
DEPTS = [("CS", "Computer Science"), ("SE", "Software Engineering"),
         ("AI", "Artificial Intelligence"), ("MA", "Mathematics"),
         ("BA", "Business Administration")]

# (dept index, code, title, credits, prerequisite codes)
COURSE_SPEC = [
    (0, "CS101", "Programming Fundamentals", 4, []), (0, "CS102", "Discrete Mathematics", 3, []),
    (0, "CS103", "Computer Organization", 3, []), (0, "CS201", "Data Structures", 4, ["CS101"]),
    (0, "CS202", "Algorithms", 3, ["CS102"]), (0, "CS203", "Operating Systems", 4, ["CS103"]),
    (0, "DB301", "Database Systems", 4, ["CS201"]), (0, "CS302", "Computer Networks", 3, ["CS202", "CS203"]),
    (1, "SE101", "Introduction to Software Engineering", 3, []), (1, "SE102", "Web Basics", 3, []),
    (1, "SE103", "Object-Oriented Programming", 4, []), (1, "SE201", "Software Requirements", 3, ["SE101"]),
    (1, "SE202", "Web Development", 4, ["SE102"]), (1, "SE203", "Software Design", 3, ["SE103"]),
    (1, "SE301", "Software Testing", 3, ["SE201"]), (1, "SE302", "DevOps and Cloud", 3, ["SE202", "SE203"]),
    (2, "AI101", "Introduction to Artificial Intelligence", 3, []), (2, "AI102", "Python for Data", 3, []),
    (2, "AI103", "Linear Algebra", 3, []), (2, "AI201", "Machine Learning", 4, ["AI102"]),
    (2, "AI202", "Probability and Statistics", 3, ["AI103"]), (2, "AI203", "Knowledge Representation", 3, ["AI101"]),
    (2, "AI301", "Deep Learning", 4, ["AI201"]), (2, "AI302", "Natural Language Processing", 3, ["AI202", "AI203"]),
    (3, "MA101", "Calculus I", 4, []), (3, "MA102", "Introduction to Logic", 3, []),
    (3, "MA103", "Statistics Basics", 3, []), (3, "MA201", "Calculus II", 4, ["MA101"]),
    (3, "MA202", "Number Theory", 3, ["MA102"]), (3, "MA203", "Applied Statistics", 3, ["MA103"]),
    (3, "MA301", "Real Analysis", 4, ["MA201"]), (3, "MA302", "Optimization", 3, ["MA202", "MA203"]),
    (4, "BA101", "Principles of Management", 3, []), (4, "BA102", "Microeconomics", 3, []),
    (4, "BA103", "Financial Accounting", 3, []), (4, "BA201", "Marketing", 3, ["BA101"]),
    (4, "BA202", "Macroeconomics", 3, ["BA102"]), (4, "BA203", "Corporate Finance", 3, ["BA103"]),
    (4, "BA301", "Business Analytics", 3, ["BA201"]), (4, "BA302", "Operations Management", 3, ["BA202", "BA203"]),
]

# id, name, start, end, registration start, registration end, graded
SEMS = [
    (1, "Fall 2025",   date(2025, 9, 1),  date(2026, 1, 10), date(2025, 8, 15),  date(2025, 9, 14), True),
    (2, "Spring 2026", date(2026, 2, 23), date(2026, 7, 5),  date(2026, 1, 20),  date(2026, 3, 5),  True),
    (3, "Fall 2026",   date(2026, 9, 7),  date(2027, 1, 10), date(2026, 8, 15),  date(2026, 9, 20), False),
    (4, "Spring 2027", date(2027, 2, 22), date(2027, 7, 4),  date(2026, 11, 30), date(2027, 2, 28), False),
]

# teaching blocks: weekday pattern x start period (every class is 2 periods long)
PATTERNS = [(1, 3), (2, 4), (5,)]
SLOTS = [1, 3, 5, 7, 9]
BLOCKS = [(p, s) for p in PATTERNS for s in SLOTS]   # 15 blocks; different blocks never overlap

BUILDINGS = [("Building A", 60), ("Building B", 50), ("Building C", 50), ("Building D", 40)]

FIRST_M = ["Wei", "Jun", "Hao", "Ming", "Lei", "Ahmed", "Omar", "Yusuf", "Hassan", "Karim", "Arjun", "Rohan",
           "Daniel", "Michael", "Samuel", "David", "Joseph", "Ibrahim", "Bilal", "Tariq", "Kenji", "Minh", "Stefan"]
FIRST_F = ["Li", "Mei", "Yan", "Xiu", "Fang", "Fatima", "Aisha", "Zainab", "Maryam", "Sara", "Priya", "Anita",
           "Emma", "Grace", "Hana", "Nora", "Linh", "Amina", "Layla", "Sofia", "Ruth", "Mina", "Yuki", "Elena"]
LAST = ["Wang", "Li", "Zhang", "Liu", "Chen", "Yang", "Huang", "Zhao", "Wu", "Zhou", "Khan", "Ahmed", "Hussain",
        "Sharma", "Patel", "Singh", "Nguyen", "Tran", "Kim", "Park", "Smith", "Brown", "Mensah", "Okafor",
        "Hasan", "Sultana", "Rao", "Das", "Lopez", "Costa"]
TITLES = ["Lecturer", "Assistant Professor", "Associate Professor", "Professor"]
METHODS = ["alipay", "wechat_pay", "bank_transfer", "card", "cash"]


def person():
    g = rng.choice("MF")
    return g, f"{rng.choice(FIRST_M if g == 'M' else FIRST_F)} {rng.choice(LAST)}"


def rand_date(a, b):
    return a + timedelta(days=rng.randint(0, (b - a).days))


def q(v):
    if v is None:
        return "NULL"
    if isinstance(v, (int, float)):
        return repr(v) if isinstance(v, float) else str(v)
    return "'" + str(v).replace("\\", "\\\\").replace("'", "''") + "'"


def money(x):
    return f"{x:.2f}"


# ------------------------------------------------------------------ build entities
departments = [dict(id=i + 1, code=c, name=n) for i, (c, n) in enumerate(DEPTS)]

teachers = []
for i in range(60):
    g, nm = person()
    teachers.append(dict(id=i + 1, no=f"T{i + 1:03d}", name=nm, email=f"t{i + 1:03d}@campus.example",
                         title=rng.choice(TITLES), dept=i // 12,
                         status="inactive" if i in (47, 59) else "active"))

code_to_id = {spec[1]: i + 1 for i, spec in enumerate(COURSE_SPEC)}
courses = []
for i, (d, code, title, cr, pre) in enumerate(COURSE_SPEC):
    level = int(code[-3])
    courses.append(dict(id=i + 1, code=code, title=title, credits=cr, dept=d, level=level,
                        prereq=[code_to_id[p] for p in pre], cap=40 if level == 3 else 50))
prereq_rows = [(c["id"], p) for c in courses for p in c["prereq"]]

classrooms = []
for b, cap in BUILDINGS:
    for r in range(101, 111):
        classrooms.append(dict(id=len(classrooms) + 1, building=b, room=str(r), cap=cap))

students = []
inactive_pool = set(rng.sample(range(700), 25))
for i in range(1000):
    g, nm = person()
    first_sem = 1 if i < 700 else (2 if i < 900 else 3)
    reg_start = SEMS[first_sem - 1][4]
    students.append(dict(id=i + 1, no=f"S{i + 1:04d}", name=nm, gender=g, email=f"s{i + 1:04d}@campus.example",
                         joined=reg_start - timedelta(days=rng.randint(5, 14)),
                         dept=rng.choices(range(5), weights=[25, 20, 25, 10, 20])[0],
                         first_sem=first_sem, inactive=i in inactive_pool,
                         ability=rng.gauss(72, 9), att_rate=min(1.0, max(0.4, rng.gauss(0.88, 0.09)))))

# ------------------------------------------------------------------ simulate the semesters
passed = {s["id"]: set() for s in students}
sections, meetings, sessions, enrollments, attendance = [], [], [], [], []
invoices, payments, audits = [], [], []
blocked = set()          # students with an overdue unpaid invoice (cannot register, BR-11)
sec_counter = [0]


def eligible(st):
    done = passed[st["id"]]
    return [c for c in courses if c["id"] not in done and all(p in done for p in c["prereq"])]


def choose_courses(st, k):
    pool = eligible(st)
    chosen = []
    while pool and len(chosen) < k:
        w = [3 if c["dept"] == st["dept"] else 1 for c in pool]
        c = rng.choices(pool, w)[0]
        chosen.append(c)
        pool.remove(c)
    return chosen, pool


for sid, sname, sstart, send, rstart, rend, graded in SEMS:
    # ---- who registers, and for which courses
    plan = []
    for st in students:
        if st["first_sem"] > sid or (st["inactive"] and sid >= 3):
            continue
        if sid == 4:
            if st["id"] in blocked or rng.random() > 0.55:
                continue
            k = rng.randint(2, 4)
        else:
            k = 5
        chosen, rest = choose_courses(st, k)
        if chosen:
            plan.append((st, chosen, rest))
    demand = {c["id"]: 0 for c in courses}
    for st, chosen, _ in plan:
        for c in chosen:
            demand[c["id"]] += 1

    # ---- open sections with a teacher, a time block and a room (no clashes by construction)
    block_rooms = {b: set() for b in BLOCKS}
    teacher_blocks = {t["id"]: set() for t in teachers}
    teacher_load = {t["id"]: 0 for t in teachers}
    sem_sections = {c["id"]: [] for c in courses}
    for c in courses:
        n = -(-demand[c["id"]] // int(c["cap"] * 0.85))
        if sid >= 3 or c["level"] == 1:
            n = max(n, 1)
        for no in range(1, n + 1):
            blocks = BLOCKS[:]
            rng.shuffle(blocks)
            done = False
            for b in blocks:
                pool = [t for t in teachers if t["dept"] == c["dept"] and t["status"] == "active"
                        and b not in teacher_blocks[t["id"]]]
                rooms = [r for r in classrooms if r["cap"] >= c["cap"] and r["id"] not in block_rooms[b]]
                if not pool or not rooms:
                    continue
                least = min(teacher_load[t["id"]] for t in pool)
                t = rng.choice([t for t in pool if teacher_load[t["id"]] == least])
                r = rng.choice(rooms)
                sec_counter[0] += 1
                sec = dict(id=sec_counter[0], course=c, sem=sid, no=no, teacher=t["id"], cap=c["cap"],
                           block=b, room=r["id"], active=[])
                sections.append(sec)
                sem_sections[c["id"]].append(sec)
                teacher_blocks[t["id"]].add(b)
                teacher_load[t["id"]] += 1
                block_rooms[b].add(r["id"])
                for wd in b[0]:
                    meetings.append(dict(id=len(meetings) + 1, sec=sec["id"], room=r["id"], wd=wd,
                                         sp=b[1], ep=b[1] + 1))
                done = True
                break
            if not done:
                sys.exit("could not place a section (no free teacher/room); change the seed or sizes")

    # ---- place students into sections: free seat, no time-block clash
    order = plan[:]
    rng.shuffle(order)
    sem_enr = []
    for st, chosen, rest in order:
        used, mine = set(), []
        queue = list(chosen)
        spare = rest[:]
        rng.shuffle(spare)
        while queue:
            c = queue.pop(0)
            options = [s for s in sem_sections[c["id"]] if len(s["active"]) < s["cap"] and s["block"] not in used]
            if not options:
                if spare:                     # try a different eligible course instead
                    queue.append(spare.pop())
                continue
            s = rng.choices(options, [s["cap"] - len(s["active"]) for s in options])[0]
            s["active"].append(st["id"])
            used.add(s["block"])
            mine.append(s)
        lo = max(rstart, st["joined"])
        hi = rend if sid != 4 else TODAY
        for s in mine:
            sem_enr.append(dict(student=st["id"], sec=s, on=rand_date(lo, hi), status="active", score=None))

    sem_enr.sort(key=lambda e: (e["student"], e["sec"]["id"]))
    for e in sem_enr:
        e["id"] = len(enrollments) + 1
        enrollments.append(e)

    # ---- a few drops (never enrollment 1: the constraint tests rely on it)
    by_student = {}
    for e in sem_enr:
        by_student.setdefault(e["student"], []).append(e)
    for stid, lst in by_student.items():
        if len(lst) > 1 and rng.random() < 0.04:
            e = rng.choice(lst)
            if e["id"] != 1:
                e["status"] = "dropped"
                e["sec"]["active"].remove(stid)

    # ---- scores (graded semesters only), then pass lists for later eligibility
    if graded:
        for e in sem_enr:
            if e["status"] != "active":
                continue
            st = students[e["student"] - 1]
            mean = st["ability"] - (3 if e["sec"]["course"]["level"] == 3 else 0)
            e["score"] = round(min(100.0, max(20.0, rng.gauss(mean, 8))), 1)
        pool = [e for e in sem_enr if e["status"] == "active"]
        for e in rng.sample(pool, 200):               # registrar corrections, logged in grade_audit
            if e["id"] == 1:
                continue
            old = e["score"]
            new = round(min(100.0, max(0.0, old + rng.choice([-1, 1]) * rng.randint(1, 8))), 1)
            if new == old:
                continue
            e["score"] = new
            day = (send + timedelta(days=rng.randint(1, 8)))
            audits.append(dict(enr=e["id"], old=old, new=new,
                               by=rng.choice(["registrar_app@localhost", "root@localhost"]),
                               at=datetime(day.year, day.month, day.day, rng.randint(9, 17), rng.randint(0, 59),
                                           rng.randint(0, 59))))
        for e in sem_enr:
            if e["status"] == "active" and e["score"] >= 60:
                passed[e["student"]].add(e["sec"]["course"]["id"])

    # ---- class sessions (one recorded session per week, 16 weeks) and attendance
    for s in sections:
        if s["sem"] != sid:
            continue
        first_wd = s["block"][0][0]
        s["sessions"] = []
        for i in range(16):
            d = sstart + timedelta(days=7 * i + first_wd - 1)
            sessions.append(dict(id=len(sessions) + 1, sec=s["id"], date=d, topic=f"Lecture {i + 1}"))
            s["sessions"].append(sessions[-1])
    if sid <= 3:
        for e in sem_enr:
            if e["status"] != "active":
                continue
            st = students[e["student"] - 1]
            rate = min(1.0, max(0.3, st["att_rate"] + rng.gauss(0, 0.04)))
            for ses in e["sec"]["sessions"]:
                if ses["date"] > TODAY:
                    continue
                if rng.random() < rate:
                    mark = "late" if rng.random() < 0.09 else "present"
                else:
                    mark = "excused" if rng.random() < 0.2 else "absent"
                attendance.append((e["id"], ses["id"], e["sec"]["id"], mark))

    # ---- invoices and payments for semesters 1-3
    if sid <= 3:
        credits = {}
        for e in sem_enr:
            if e["status"] == "active":
                credits[e["student"]] = credits.get(e["student"], 0) + e["sec"]["course"]["credits"]
        for stid in sorted(credits):
            amount = credits[stid] * TUITION_PER_CREDIT
            issue = rend
            due = issue + timedelta(days=30)
            inv = dict(id=len(invoices) + 1, student=stid, sem=sid, amount=amount, issue=issue, due=due)
            invoices.append(inv)
            if sid < 3:
                kind = "full"
            else:
                u = rng.random()
                kind = "full" if u < 0.84 else ("partial" if u < 0.92 else "none")
            late = rng.random() < (0.10 if sid == 3 else 0.05)
            last_day = due + timedelta(days=rng.randint(1, 20)) if late and kind == "full" else due
            pay_list = []
            if kind == "full":
                if rng.random() < 0.22:           # two instalments
                    first = int(round(amount * 0.6))
                    d1 = rand_date(issue, issue + timedelta(days=12))
                    d2 = rand_date(d1, last_day)
                    pay_list = [(first, d1), (amount - first, d2)]
                else:
                    pay_list = [(amount, rand_date(issue, last_day))]
            elif kind == "partial":
                part = int(round(amount * rng.uniform(0.3, 0.7)))
                pay_list = [(part, rand_date(issue, due))]
            for amt, d in pay_list:
                paid = datetime(d.year, d.month, d.day, rng.randint(8, 20), rng.randint(0, 59), rng.randint(0, 59))
                payments.append(dict(id=len(payments) + 1, inv=inv["id"], amount=amt, at=paid,
                                     method=rng.choice(METHODS), ref=f"PAY{len(payments) + 1:07d}"))
            if sid == 3 and kind != "full":
                blocked.add(stid)

    # ---- one seat left / full section for the concurrency demos (semester 4 only)
    if sid == 4:
        ranked = sorted((s for s in sections if s["sem"] == 4), key=lambda s: -len(s["active"]))
        one_left, full = ranked[0], ranked[1]
        one_left["cap"] = len(one_left["active"]) + 1
        full["cap"] = len(full["active"])
        DEMO = (one_left, full)

# ------------------------------------------------------------------ user accounts
def pw_hash(login):
    salt = hashlib.sha256(f"{SEED}:{login}".encode()).hexdigest()[:32]
    dk = hashlib.pbkdf2_hmac("sha256", DEMO_PASSWORD.encode(), bytes.fromhex(salt), PBKDF2_ITER)
    return f"pbkdf2_sha256${PBKDF2_ITER}${salt}${dk.hex()}"


accounts = []
for login, role in [("admin", "administrator"), ("registrar1", "registrar"), ("registrar2", "registrar"),
                    ("finance1", "finance"), ("finance2", "finance")]:
    accounts.append((len(accounts) + 1, login, pw_hash(login), role, "active", None, None))
for t in teachers:
    login = t["no"].lower()
    accounts.append((len(accounts) + 1, login, pw_hash(login), "teacher",
                     "active" if t["status"] == "active" else "inactive", None, t["id"]))
for s in students:
    login = s["no"].lower()
    accounts.append((len(accounts) + 1, login, pw_hash(login), "student",
                     "inactive" if s["inactive"] else "active", s["id"], None))

# ------------------------------------------------------------------ write the SQL file
counts = {}


def emit(f, table, cols, rows, batch=500):
    counts[table] = len(rows)
    for i in range(0, len(rows), batch):
        chunk = rows[i:i + batch]
        f.write(f"INSERT INTO {table} ({', '.join(cols)}) VALUES\n")
        f.write(",\n".join("(" + ", ".join(q(v) for v in r) + ")" for r in chunk))
        f.write(";\n")


with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    f.write("-- ============================================================================\n")
    f.write("-- 02_data.sql  -  mock data (DML), GENERATED by scripts/generate_data.py. Do not edit by hand.\n")
    f.write(f"-- Seed {SEED}; data is as of {TODAY}. All people and numbers are invented.\n")
    f.write("-- Run after 01_schema.sql. Large file: run it with the mysql client (see run_all.sql).\n")
    f.write("-- ============================================================================\n")
    f.write("USE smart_campus;\nSET NAMES utf8mb4;\nSTART TRANSACTION;\n")
    emit(f, "department", ["department_id", "code", "name"], [(d["id"], d["code"], d["name"]) for d in departments])
    emit(f, "teacher", ["teacher_id", "staff_no", "name", "email", "title", "status", "department_id"],
         [(t["id"], t["no"], t["name"], t["email"], t["title"], t["status"], t["dept"] + 1) for t in teachers])
    emit(f, "student", ["student_id", "student_no", "name", "gender", "email", "enrolled_on", "status", "department_id"],
         [(s["id"], s["no"], s["name"], s["gender"], s["email"], s["joined"].isoformat(),
           "inactive" if s["inactive"] else "active", s["dept"] + 1) for s in students])
    emit(f, "course", ["course_id", "course_code", "title", "credits", "department_id"],
         [(c["id"], c["code"], c["title"], c["credits"], c["dept"] + 1) for c in courses])
    emit(f, "course_prerequisite", ["course_id", "required_course_id"], prereq_rows)
    emit(f, "semester", ["semester_id", "name", "start_date", "end_date", "reg_start", "reg_end"],
         [(i, n, a.isoformat(), b.isoformat(), c.isoformat(), d.isoformat()) for i, n, a, b, c, d, _ in SEMS])
    emit(f, "classroom", ["classroom_id", "building", "room_no", "capacity"],
         [(r["id"], r["building"], r["room"], r["cap"]) for r in classrooms])
    emit(f, "section", ["section_id", "course_id", "semester_id", "section_no", "teacher_id", "capacity"],
         [(s["id"], s["course"]["id"], s["sem"], s["no"], s["teacher"], s["cap"]) for s in sections])
    emit(f, "section_meeting", ["meeting_id", "section_id", "classroom_id", "weekday", "start_period", "end_period"],
         [(m["id"], m["sec"], m["room"], m["wd"], m["sp"], m["ep"]) for m in meetings])
    emit(f, "enrollment", ["enrollment_id", "student_id", "section_id", "enrolled_on", "status", "final_score"],
         [(e["id"], e["student"], e["sec"]["id"], e["on"].isoformat(), e["status"],
           None if e["score"] is None else money(e["score"])) for e in enrollments])
    emit(f, "class_session", ["session_id", "section_id", "session_date", "topic"],
         [(s["id"], s["sec"], s["date"].isoformat(), s["topic"]) for s in sessions])
    emit(f, "attendance", ["enrollment_id", "session_id", "section_id", "mark"], attendance, batch=1000)
    emit(f, "invoice", ["invoice_id", "student_id", "semester_id", "amount", "issue_date", "due_date"],
         [(i["id"], i["student"], i["sem"], money(i["amount"]), i["issue"].isoformat(), i["due"].isoformat())
          for i in invoices])
    emit(f, "payment", ["payment_id", "invoice_id", "amount", "paid_at", "method", "reference"],
         [(p["id"], p["inv"], money(p["amount"]), p["at"].strftime("%Y-%m-%d %H:%M:%S"), p["method"], p["ref"])
          for p in payments])
    emit(f, "user_account", ["account_id", "login_name", "password_hash", "role", "status", "student_id", "teacher_id"],
         accounts)
    emit(f, "grade_audit", ["audit_id", "enrollment_id", "old_score", "new_score", "changed_by", "changed_at"],
         [(i + 1, a["enr"], money(a["old"]), money(a["new"]), a["by"], a["at"].strftime("%Y-%m-%d %H:%M:%S"))
          for i, a in enumerate(sorted(audits, key=lambda a: a["at"]))])
    f.write("COMMIT;\n")

active = sum(1 for e in enrollments if e["status"] == "active")
print("rows written:")
for k, v in counts.items():
    print(f"  {k:20s}{v:>9,}")
print(f"enrollments: {active} active, {len(enrollments) - active} dropped")
print(f"students blocked from Spring 2027 registration (overdue invoice): {len(blocked)}")
print(f"demo: section {DEMO[0]['id']} ({DEMO[0]['course']['code']}) has 1 seat left; "
      f"section {DEMO[1]['id']} ({DEMO[1]['course']['code']}) is full")
print("size:", os.path.getsize(OUT) // 1024, "KB ->", os.path.normpath(OUT))
