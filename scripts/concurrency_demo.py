"""Two-session concurrency demos for Phase 5 (owner: Baqir).

Run one scenario at a time:
    py -3.11 scripts/concurrency_demo.py race-unsafe     # last seat WITHOUT locking  -> over-booked
    py -3.11 scripts/concurrency_demo.py race-safe       # last seat WITH FOR UPDATE  -> exactly one wins
    py -3.11 scripts/concurrency_demo.py race-proc       # the same race through sp_enroll_student
    py -3.11 scripts/concurrency_demo.py dirty           # dirty read (READ UNCOMMITTED vs READ COMMITTED)
    py -3.11 scripts/concurrency_demo.py nonrepeatable   # non-repeatable read (READ COMMITTED vs REPEATABLE READ)
    py -3.11 scripts/concurrency_demo.py phantom         # phantom read (READ COMMITTED / REPEATABLE READ / SERIALIZABLE)
    py -3.11 scripts/concurrency_demo.py deadlock        # a real deadlock, victim chosen by InnoDB
    py -3.11 scripts/concurrency_demo.py pay-race        # two simultaneous full payments of one invoice (sp_pay_invoice)
    py -3.11 scripts/concurrency_demo.py all

Each script opens TWO database connections ("Session A" and "Session B"), exactly like two
Workbench tabs, and prints every step in order. The same steps are written by hand in
sql/07_transactions.sql and sql/10_concurrency.sql. Needs a .env file (see .env.example).
Uses only demo rows from Esa's seed data: section 370 (capacity 40, one seat left), students 2 and 4,
enrollments 8001 and 8002 (Fall 2026, final_score NULL), and one tuition invoice (pay-race).
"""
import os
import sys
import threading
import time

try:
    import mysql.connector
    from dotenv import load_dotenv
except ImportError:
    sys.exit("Missing packages. Run: py -3.11 -m pip install -r requirements.txt")

load_dotenv()
T0 = time.time()


def log(who, text):
    print(f"[{time.time() - T0:5.1f}s] {who:9} {text}", flush=True)


def connect():
    return mysql.connector.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"), port=int(os.getenv("DB_PORT", "3306")),
        user=os.getenv("DB_USER", "root"), password=os.getenv("DB_PASSWORD", ""),
        database=os.getenv("DB_NAME", "smart_campus"), autocommit=True)


class Session:
    """One database connection with a name, so the output reads like a two-column script."""

    def __init__(self, name):
        self.name = name
        self.conn = connect()
        self.cur = self.conn.cursor()

    def run(self, sql, params=None, show=True):
        """Execute one statement, log it and return its rows (if any)."""
        if show:
            log(self.name, sql if len(sql) < 110 else sql[:107] + "...")
        self.cur.execute(sql, params)
        if self.cur.with_rows:
            rows = self.cur.fetchall()
            if show:
                log(self.name, f"   -> {rows}")
            return rows
        return None

    def close(self):
        self.conn.close()


def reset_race():
    s = Session("reset")
    s.run("DELETE FROM enrollment WHERE student_id IN (2,4) AND section_id = 370", show=False)
    s.close()


def seats_report():
    s = Session("check")
    rows = s.run("SELECT capacity, (SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status='active') "
                 "FROM section WHERE section_id = 370", show=False)
    s.close()
    cap, taken = rows[0]
    verdict = "OVER-BOOKED (rule broken!)" if taken > cap else "OK (rule kept)"
    log("RESULT", f"section 370: capacity {cap}, enrolled {taken} -> {verdict}")


# ---------------------------------------------------------------- Scenario 1: last seat
def race_unsafe():
    print("\n=== Scenario 1A: last seat, NO locking (read first, insert later) ===")
    reset_race()
    barrier = threading.Barrier(2)

    def student(name, sid):
        s = Session(name)
        s.run("START TRANSACTION")
        left = s.run("SELECT CAST(sec.capacity AS SIGNED) - COUNT(e.enrollment_id) FROM section sec "
                     "LEFT JOIN enrollment e ON e.section_id = sec.section_id AND e.status='active' "
                     "WHERE sec.section_id = 370 GROUP BY sec.capacity")[0][0]
        barrier.wait()                       # both have now looked and BOTH saw 1 seat left
        if left > 0:
            s.run("INSERT INTO enrollment (student_id, section_id, enrolled_on) VALUES (%s, 370, CURDATE())", (sid,))
            s.run("COMMIT")
        else:
            s.run("ROLLBACK")
        s.close()

    ts = [threading.Thread(target=student, args=("Session A", 2)),
          threading.Thread(target=student, args=("Session B", 4))]
    [t.start() for t in ts]; [t.join() for t in ts]
    seats_report()
    reset_race()


def race_safe():
    print("\n=== Scenario 1B: last seat WITH row lock (SELECT ... FOR UPDATE) ===")
    reset_race()
    a_has_lock = threading.Event()

    def student(name, sid, hold):
        s = Session(name)
        s.run("START TRANSACTION")
        if name == "Session B":
            a_has_lock.wait()                # make sure A is first, so we can SEE B wait
        cap = s.run("SELECT capacity FROM section WHERE section_id = 370 FOR UPDATE")[0][0]
        if name == "Session A":
            a_has_lock.set()
        taken = s.run("SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status='active'")[0][0]
        if hold:
            time.sleep(2)                    # A "thinks" for 2 s while holding the lock; B is blocked
        if taken < cap:
            s.run("INSERT INTO enrollment (student_id, section_id, enrolled_on) VALUES (%s, 370, CURDATE())", (sid,))
            s.run("COMMIT")
            log(name, "got the seat")
        else:
            s.run("ROLLBACK")
            log(name, "seat taken -> rejected")
        s.close()

    ts = [threading.Thread(target=student, args=("Session A", 2, True)),
          threading.Thread(target=student, args=("Session B", 4, False))]
    [t.start() for t in ts]; [t.join() for t in ts]
    seats_report()
    reset_race()


def race_proc():
    print("\n=== Scenario 1C: last seat through the stored procedure sp_enroll_student ===")
    reset_race()
    barrier = threading.Barrier(2)

    def student(name, sid):
        s = Session(name)
        barrier.wait()
        s.run("CALL sp_enroll_student(%s, 370, @st, @msg)", (sid,))
        log(name, f"   -> {s.run('SELECT @st, @msg', show=False)}")
        s.close()

    ts = [threading.Thread(target=student, args=("Session A", 2)),
          threading.Thread(target=student, args=("Session B", 4))]
    [t.start() for t in ts]; [t.join() for t in ts]
    seats_report()
    reset_race()


# ---------------------------------------------------------------- Isolation levels
def _grade(s):
    return s.run("SELECT final_score FROM enrollment WHERE enrollment_id = 8001")[0][0]


def _restore_grade():
    s = Session("reset")
    s.run("UPDATE enrollment SET final_score = NULL WHERE enrollment_id IN (8001, 8002)", show=False)
    s.run("DELETE FROM grade_audit WHERE audit_id > 398", show=False)   # keep Esa's 398 seed rows
    s.close()


def dirty():
    for level in ("READ UNCOMMITTED", "READ COMMITTED"):
        print(f"\n=== Dirty read test, Session A isolation = {level} ===")
        _restore_grade()
        a, b = Session("Session A"), Session("Session B")
        a.run(f"SET SESSION TRANSACTION ISOLATION LEVEL {level}")
        a.run("START TRANSACTION")
        b.run("START TRANSACTION")
        b.run("UPDATE enrollment SET final_score = 99 WHERE enrollment_id = 8001")     # NOT committed
        seen = _grade(a)
        log("RESULT", "A saw 99 = DIRTY READ (data that never officially existed)" if seen == 99
            else "A did not see the uncommitted 99 = no dirty read")
        b.run("ROLLBACK")
        _grade(a)
        a.run("COMMIT"); a.close(); b.close()
    _restore_grade()


def nonrepeatable():
    for level in ("READ COMMITTED", "REPEATABLE READ"):
        print(f"\n=== Non-repeatable read test, Session A isolation = {level} ===")
        _restore_grade()
        a, b = Session("Session A"), Session("Session B")
        a.run(f"SET SESSION TRANSACTION ISOLATION LEVEL {level}")
        a.run("START TRANSACTION")
        first = _grade(a)
        b.run("UPDATE enrollment SET final_score = 77 WHERE enrollment_id = 8001")      # autocommit = committed
        second = _grade(a)
        log("RESULT", f"A read {first} then {second}: " +
            ("NON-REPEATABLE READ (same query, different answer)" if first != second else "repeatable"))
        a.run("COMMIT"); a.close(); b.close()
    _restore_grade()


def phantom():
    for level in ("READ COMMITTED", "REPEATABLE READ", "SERIALIZABLE"):
        print(f"\n=== Phantom read test, Session A isolation = {level} ===")
        reset_race()
        a, b = Session("Session A"), Session("Session B")
        a.run(f"SET SESSION TRANSACTION ISOLATION LEVEL {level}")
        b.run("SET SESSION innodb_lock_wait_timeout = 3")
        q = "SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active'"
        a.run("START TRANSACTION")
        n1 = a.run(q)[0][0]
        try:
            b.run("INSERT INTO enrollment (student_id, section_id, enrolled_on) VALUES (2, 370, CURDATE())")   # autocommit
            inserted = True
        except mysql.connector.Error as e:
            inserted = False
            log("Session B", f"   -> BLOCKED / refused: {e.msg}")
        n2 = a.run(q)[0][0]
        extra = ""
        if level == "REPEATABLE READ":
            n3 = a.run(q + " FOR UPDATE")[0][0]      # a LOCKING read sees the newest committed data
            extra = f"; with FOR UPDATE A sees {n3}"
        log("RESULT", f"A counted {n1} then {n2}{extra}: " +
            ("PHANTOM ROW appeared" if n1 != n2 else
             ("no phantom for the plain SELECT" if inserted else "no phantom (B was even blocked)")))
        a.run("COMMIT"); a.close(); b.close()
    reset_race()


# ---------------------------------------------------------------- Deadlock
def deadlock():
    print("\n=== Deadlock: A locks row 1 then wants row 2; B locks row 2 then wants row 1 ===")
    _restore_grade()
    ready = threading.Barrier(2)
    result = {}

    def worker(name, first, second):
        s = Session(name)
        s.run("START TRANSACTION")
        s.run(f"UPDATE enrollment SET final_score = 50 WHERE enrollment_id = {first}")
        ready.wait(); time.sleep(0.5 if name == "Session A" else 1.0)
        try:
            s.run(f"UPDATE enrollment SET final_score = 60 WHERE enrollment_id = {second}")
            s.run("COMMIT"); result[name] = "committed"
        except mysql.connector.Error as e:
            result[name] = f"VICTIM (error {e.errno}: {e.msg})"
            try: s.run("ROLLBACK")
            except Exception: pass
        s.close()

    ts = [threading.Thread(target=worker, args=("Session A", 8001, 8002)),
          threading.Thread(target=worker, args=("Session B", 8002, 8001))]
    [t.start() for t in ts]; [t.join() for t in ts]
    for k, v in result.items():
        log("RESULT", f"{k}: {v}")
    s = Session("status")
    out = s.run("SHOW ENGINE INNODB STATUS", show=False)[0][2]
    start = out.find("LATEST DETECTED DEADLOCK")
    print("\n--- excerpt of SHOW ENGINE INNODB STATUS ---")
    print(out[start:start + 1500] if start >= 0 else "(no deadlock section found)")
    s.close()
    _restore_grade()
    _restore_grade()



# ---------------------------------------------------------------- Tuition payment race
def pay_race():
    print("\n=== Two simultaneous full payments of the same invoice (through sp_pay_invoice) ===")
    s0 = Session("setup")
    s0.run("DELETE FROM payment WHERE reference = 'BAQIR-DEMO-RACE'", show=False)
    inv, bal = s0.run("SELECT invoice_id, balance FROM v_invoice_balance WHERE balance BETWEEN 1000 AND 6000 "
                      "ORDER BY invoice_id LIMIT 1", show=False)[0]
    log("setup", f"invoice {inv} has an open balance of {bal}; both students try to pay all of it")
    barrier = threading.Barrier(2)

    def payer(name):
        s = Session(name)
        barrier.wait()
        s.run("CALL sp_pay_invoice(%s, %s, 'alipay', 'BAQIR-DEMO-RACE', @st, @msg)", (inv, bal))
        log(name, f"   -> {s.run('SELECT @st, @msg', show=False)}")
        s.close()

    ts = [threading.Thread(target=payer, args=("Session A",)), threading.Thread(target=payer, args=("Session B",))]
    [t.start() for t in ts]; [t.join() for t in ts]
    left = s0.run("SELECT balance FROM v_invoice_balance WHERE invoice_id = %s", (inv,), show=False)[0][0]
    log("RESULT", f"final balance {left}: " + ("OK, exactly one payment was accepted" if left == 0 else "WRONG"))
    s0.run("DELETE FROM payment WHERE reference = 'BAQIR-DEMO-RACE'", show=False)
    s0.close()


SCENARIOS = {"race-unsafe": race_unsafe, "race-safe": race_safe, "race-proc": race_proc,
             "dirty": dirty, "nonrepeatable": nonrepeatable, "phantom": phantom, "deadlock": deadlock,
             "pay-race": pay_race}

if __name__ == "__main__":
    choice = sys.argv[1] if len(sys.argv) > 1 else ""
    if choice == "all":
        for fn in SCENARIOS.values():
            fn()
    elif choice in SCENARIOS:
        SCENARIOS[choice]()
    else:
        sys.exit(__doc__)
