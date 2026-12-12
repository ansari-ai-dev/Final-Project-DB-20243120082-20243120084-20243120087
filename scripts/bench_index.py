"""Index benchmark: median time of each query BEFORE and AFTER creating its index.
Phase 4, owner: Baqir.   Run:  py -3.11 scripts/bench_index.py
Needs the big table from sql/09_index_test.sql (perf_enrollment) and a .env file
(copy .env.example to .env and fill in DB_PASSWORD; .env is never committed).
"""
import os
import statistics
import sys
import time

try:
    import mysql.connector
    from dotenv import load_dotenv
except ImportError:
    sys.exit("Missing packages. Run: py -3.11 -m pip install -r requirements.txt")

RUNS = 7  # run each query this many times; the first run is a warm-up and is thrown away

TESTS = [
    # (name, SQL, index name, CREATE INDEX statement)
    ("T1 student lookup", "SELECT * FROM perf_enrollment WHERE student_id = 12345",
     "idx_perf_student", "CREATE INDEX idx_perf_student ON perf_enrollment (student_id)"),
    ("T2 one-week range",
     "SELECT COUNT(*) FROM perf_enrollment WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-03-08'",
     "idx_perf_date", "CREATE INDEX idx_perf_date ON perf_enrollment (enrolled_at)"),
    ("T3 section+status", "SELECT * FROM perf_enrollment WHERE section_id = 777 AND status = 'enrolled'",
     "idx_perf_section_status", "CREATE INDEX idx_perf_section_status ON perf_enrollment (section_id, status)"),
    ("T4 status only (low cardinality)",
     "SELECT COUNT(*), AVG(grade) FROM perf_enrollment WHERE status = 'dropped'",
     "idx_perf_status", "CREATE INDEX idx_perf_status ON perf_enrollment (status)"),
]


def timed(cur, sql):
    """Return the median time in milliseconds over RUNS runs (first run discarded)."""
    times = []
    for i in range(RUNS + 1):
        start = time.perf_counter()
        cur.execute(sql)
        cur.fetchall()                      # read all rows, like a real client
        if i > 0:
            times.append((time.perf_counter() - start) * 1000)
    return statistics.median(times)


def index_exists(cur, name):
    cur.execute("SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = DATABASE() "
                "AND table_name = 'perf_enrollment' AND index_name = %s", (name,))
    return cur.fetchone()[0] > 0


def main():
    load_dotenv()
    conn = mysql.connector.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"), port=int(os.getenv("DB_PORT", "3306")),
        user=os.getenv("DB_USER", "root"), password=os.getenv("DB_PASSWORD", ""),
        database=os.getenv("DB_NAME", "smart_campus"))
    cur = conn.cursor()
    cur.execute("SELECT COUNT(*) FROM perf_enrollment")
    print(f"perf_enrollment rows: {cur.fetchone()[0]:,}   (median of {RUNS} runs, milliseconds)\n")
    print(f"{'test':36} {'before':>10} {'after':>10} {'change':>10}")
    for name, sql, idx, create in TESTS:
        if index_exists(cur, idx):
            cur.execute(f"DROP INDEX {idx} ON perf_enrollment")
        cur.execute("ANALYZE TABLE perf_enrollment"); cur.fetchall()
        before = timed(cur, sql)
        cur.execute(create)
        cur.execute("ANALYZE TABLE perf_enrollment"); cur.fetchall()
        after = timed(cur, sql)
        print(f"{name:36} {before:10.2f} {after:10.2f} {before / after:9.1f}x")
    print("\nA change below 1.0x means the index made the query SLOWER (report it honestly).")
    conn.close()


if __name__ == "__main__":
    main()
