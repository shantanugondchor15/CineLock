# init_db.py
"""
Automated Database Initialization Script for Movie Ticketing System.
Executes schema, procedures, triggers, views, sample data, and optimization indexes.
Works with both mysql.connector and PyMySQL.
"""
import os
import sys
import re
from app.config import Config

# Select driver
DRIVER = None
try:
    import mysql.connector
    DRIVER = "mysql.connector"
except ImportError:
    try:
        import pymysql
        DRIVER = "pymysql"
    except ImportError:
        print("[ERROR] Neither 'mysql-connector-python' nor 'pymysql' is installed.")
        sys.exit(1)

def get_server_connection():
    """Connects to MySQL server (without selecting database initially)."""
    if DRIVER == "mysql.connector":
        return mysql.connector.connect(
            host=Config.DB_HOST,
            port=Config.DB_PORT,
            user=Config.DB_USER,
            password=Config.DB_PASSWORD,
            autocommit=True
        )
    else:
        return pymysql.connect(
            host=Config.DB_HOST,
            port=Config.DB_PORT,
            user=Config.DB_USER,
            password=Config.DB_PASSWORD,
            autocommit=True
        )

def execute_sql_file(file_path):
    """Executes a SQL file handling standard statements and DELIMITER $$ blocks."""
    print(f" -> Executing: {os.path.basename(file_path)}...")
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()

    conn = get_server_connection()
    cur = conn.cursor()

    try:
        cur.execute(f"USE {Config.DB_NAME}")
    except Exception:
        pass

    # Normalize comments and delimiters
    # Split content considering custom DELIMITER $$
    delimiter = ";"
    statements = []
    current_stmt = []

    lines = content.splitlines()
    for line in lines:
        stripped = line.strip()
        if stripped.upper().startswith("DELIMITER"):
            parts = stripped.split()
            if len(parts) >= 2:
                delimiter = parts[1]
            continue

        if delimiter != ";" and stripped.endswith(delimiter):
            # End of delimited block
            stmt_body = stripped[:-len(delimiter)].strip()
            if stmt_body:
                current_stmt.append(stmt_body)
            full_stmt = "\n".join(current_stmt).strip()
            if full_stmt:
                statements.append(full_stmt)
            current_stmt = []
        elif delimiter == ";" and stripped.endswith(";"):
            # End of standard statement
            current_stmt.append(line)
            full_stmt = "\n".join(current_stmt).strip()
            if full_stmt:
                statements.append(full_stmt)
            current_stmt = []
        else:
            if stripped or current_stmt:
                current_stmt.append(line)

    if current_stmt:
        remainder = "\n".join(current_stmt).strip()
        if remainder:
            statements.append(remainder)

    # Execute collected statements
    executed_count = 0
    for stmt in statements:
        clean = stmt.strip()
        if not clean or clean.startswith("--") or clean.startswith("/*"):
            # If statement is entirely comments, skip
            non_comment_lines = [l for l in clean.splitlines() if not l.strip().startswith("--") and not l.strip().startswith("/*")]
            if not "".join(non_comment_lines).strip():
                continue

        try:
            cur.execute(clean)
            executed_count += 1
        except Exception as e:
            # Report and continue unless fatal
            err_msg = str(e)
            if "already exists" in err_msg.lower() or "duplicate" in err_msg.lower():
                pass
            else:
                print(f"    [WARN] In {os.path.basename(file_path)}: {e}")

    cur.close()
    conn.close()
    print(f"    [OK] Processed {executed_count} SQL blocks successfully.")

def main():
    print("=" * 70)
    print("  CineLock DBMS Database Initializer (MySQL 8 InnoDB)")
    print(f"  Driver: {DRIVER} | Host: {Config.DB_HOST}:{Config.DB_PORT} | User: {Config.DB_USER}")
    print("=" * 70)

    base_dir = os.path.dirname(os.path.abspath(__file__))
    sql_dir = os.path.join(base_dir, "sql")

    scripts = [
        "schema.sql",
        "procedures.sql",
        "views.sql",
        "data.sql",
        "triggers.sql",
        "optimization.sql"
    ]

    for s in scripts:
        full_path = os.path.join(sql_dir, s)
        if not os.path.exists(full_path):
            print(f"[ERROR] Missing file: {full_path}")
            sys.exit(1)
        execute_sql_file(full_path)

    # Verification Query
    print("\n" + "=" * 70)
    print("  Verification & Record Counts:")
    print("=" * 70)
    try:
        from app.db import execute_query
        tables = [
            "customer", "theatre", "screen", "seat", "movie",
            "show_time", "show_seat", "booking", "booking_seat",
            "payment", "seat_audit_log"
        ]
        for tbl in tables:
            res = execute_query(f"SELECT COUNT(*) AS c FROM {tbl}", fetch_one=True)
            count = res['c'] if res else 0
            print(f"  ✓ {tbl:<20} : {count:>5} records")
        print("\n  [SUCCESS] Database movie_booking_db is fully initialized and ready!")
    except Exception as e:
        print(f"  [NOTE] Verification notice: {e}")
        print("  Please ensure MySQL Server is active and credentials in .env or app/config.py match.")

if __name__ == "__main__":
    main()
