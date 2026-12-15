"""SQL injection demo (Phase 6A). Local test data only. Run: python scripts/injection_demo.py

Shows the same course search written two ways:
  1. UNSAFE: the search text is joined into the SQL string. A crafted text changes the query.
  2. SAFE:   the search text is sent as a parameter. The same text is only data.
The password is typed at the prompt and is never stored in this file.
"""
import getpass
import sys

try:
    import mysql.connector
except ImportError:
    sys.exit("Missing package. Run: python -m pip install -r requirements.txt")

NORMAL_TEXT = "Database"
# Closes the quote, adds a second SELECT that reads student emails, and comments out the rest.
ATTACK_TEXT = "zzz%' UNION SELECT student_no, email FROM student -- "


def search_unsafe(cur, text):
    """UNSAFE: builds the SQL by joining strings. Never do this."""
    sql = "SELECT course_code, title FROM course WHERE title LIKE '%" + text + "%'"
    print("  SQL sent  :", sql)
    cur.execute(sql)
    return cur.fetchall()


def search_safe(cur, text):
    """SAFE: the value travels as a parameter, so it is never read as SQL."""
    sql = "SELECT course_code, title FROM course WHERE title LIKE %s"
    print("  SQL sent  :", sql, " with parameter", repr("%" + text + "%"))
    cur.execute(sql, ("%" + text + "%",))
    return cur.fetchall()


def show(rows):
    print("  Rows      :", len(rows))
    for row in rows[:4]:
        print("   ", row)
    if len(rows) > 4:
        print("    ...")


def main():
    user = input("MySQL user [registrar_test]: ").strip() or "registrar_test"
    password = getpass.getpass("MySQL password (hidden): ")
    try:
        conn = mysql.connector.connect(
            host="127.0.0.1", port=3306, user=user, password=password, database="smart_campus"
        )
    except mysql.connector.Error as err:
        sys.exit(f"Connection failed: {err}")
    cur = conn.cursor()

    print("\n=== 1. Normal search (unsafe code, normal text) ===")
    show(search_unsafe(cur, NORMAL_TEXT))

    print("\n=== 2. UNSAFE code with the attack text: injection WORKS ===")
    print("  Search text:", repr(ATTACK_TEXT))
    try:
        show(search_unsafe(cur, ATTACK_TEXT))
        print("  Result    : student numbers and emails were returned by a course search.")
    except mysql.connector.Error as err:
        print("  Blocked by the database:", err)

    print("\n=== 3. SAFE code with the same attack text: injection FAILS ===")
    print("  Search text:", repr(ATTACK_TEXT))
    show(search_safe(cur, ATTACK_TEXT))
    print("  Result    : no rows. The text was only searched for as a course title.")

    print("\n=== 4. SAFE code, normal text: still works ===")
    show(search_safe(cur, NORMAL_TEXT))

    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
