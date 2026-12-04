"""Check Python version and MySQL connection. Run: python scripts/check_setup.py"""
import getpass
import sys

print("Python", sys.version.split()[0])
try:
    import mysql.connector
except ImportError:
    sys.exit("Missing package. Run: python -m pip install -r requirements.txt")

user = input("MySQL user [root]: ").strip() or "root"
password = getpass.getpass("MySQL password (hidden): ")
try:
    conn = mysql.connector.connect(host="127.0.0.1", port=3306, user=user, password=password)
except mysql.connector.Error as err:
    sys.exit(f"Connection failed: {err}")

cur = conn.cursor()
cur.execute("SELECT VERSION()")
print("MySQL Server", cur.fetchone()[0])
print("Setup OK")
conn.close()
