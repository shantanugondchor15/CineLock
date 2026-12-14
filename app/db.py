# app/db.py
"""
Database Access Layer using pure DB-API 2.0 (Plain SQL, No ORM).
Supports mysql.connector as primary driver with PyMySQL fallback.
"""
import logging
from app.config import Config

logger = logging.getLogger(__name__)

# Attempt importing mysql.connector, fall back gracefully to pymysql
DRIVER = None
try:
    import mysql.connector
    from mysql.connector import cursor
    DRIVER = "mysql.connector"
except ImportError:
    try:
        import pymysql
        import pymysql.cursors
        DRIVER = "pymysql"
    except ImportError:
        raise ImportError("Neither 'mysql-connector-python' nor 'pymysql' is installed. Please install one of them.")

def get_db_connection():
    """Establishes and returns a direct MySQL database connection."""
    if DRIVER == "mysql.connector":
        return mysql.connector.connect(
            host=Config.DB_HOST,
            port=Config.DB_PORT,
            user=Config.DB_USER,
            password=Config.DB_PASSWORD,
            database=Config.DB_NAME,
            autocommit=False,
            charset='utf8mb4'
        )
    else:
        return pymysql.connect(
            host=Config.DB_HOST,
            port=Config.DB_PORT,
            user=Config.DB_USER,
            password=Config.DB_PASSWORD,
            database=Config.DB_NAME,
            autocommit=False,
            charset='utf8mb4',
            cursorclass=pymysql.cursors.DictCursor
        )

def execute_query(sql, params=None, fetch_one=False, fetch_all=False, commit=False):
    """
    Executes a raw SQL statement with parameterized arguments to prevent SQL injection.
    No ORM abstraction: queries are explicit plain SQL.
    """
    conn = get_db_connection()
    try:
        if DRIVER == "mysql.connector":
            cur = conn.cursor(dictionary=True)
        else:
            cur = conn.cursor()

        cur.execute(sql, params or ())

        result = None
        if fetch_one:
            result = cur.fetchone()
        elif fetch_all:
            result = cur.fetchall()

        if commit:
            conn.commit()

        last_id = getattr(cur, 'lastrowid', None)
        cur.close()
        return result if (fetch_one or fetch_all) else last_id
    except Exception as e:
        conn.rollback()
        logger.error(f"SQL Error executing '{sql}': {e}")
        raise e
    finally:
        conn.close()

def call_proc(proc_name, args):
    """
    Calls a MySQL stored procedure using explicit CALL syntax with out-parameters.
    Returns a list-like result in positional order so callers can index by position.
    """
    conn = get_db_connection()
    try:
        if DRIVER == "mysql.connector":
            cur = conn.cursor(dictionary=True)
            raw = cur.callproc(proc_name, args)
            conn.commit()
            cur.close()

            if isinstance(raw, dict):
                normalized = []
                for i, arg in enumerate(args):
                    if arg is None:
                        key = f"{proc_name}_arg{i + 1}"
                        value = raw.get(key)
                        if value is None:
                            for k, v in raw.items():
                                if k.endswith(f"_arg{i + 1}") or k.endswith(f"arg{i + 1}"):
                                    value = v
                                    break
                        normalized.append(value)
                    else:
                        normalized.append(arg)
                return normalized

            return list(raw) if raw is not None else list(args)
        else:
            # PyMySQL callproc with OUT variables emulation via plain SQL
            cur = conn.cursor()
            in_params = []
            param_placeholders = []
            out_var_names = []

            for i, arg in enumerate(args):
                if arg is None:
                    var_name = f"@out_param_{i}"
                    out_var_names.append(var_name)
                    param_placeholders.append(var_name)
                else:
                    param_placeholders.append("%s")
                    in_params.append(arg)

            sql = f"CALL {proc_name}({', '.join(param_placeholders)})"
            cur.execute(sql, tuple(in_params))

            out_values = {}
            if out_var_names:
                select_sql = f"SELECT {', '.join(out_var_names)}"
                cur.execute(select_sql)
                out_values = cur.fetchone()

            conn.commit()
            cur.close()

            # Map back into returned list
            res_list = list(args)
            out_idx = 0
            for i, arg in enumerate(args):
                if arg is None and out_var_names:
                    var_key = out_var_names[out_idx].replace("@", "")
                    val = out_values.get(out_var_names[out_idx]) or out_values.get(var_key)
                    res_list[i] = val
                    out_idx += 1
            return res_list
    except Exception as e:
        conn.rollback()
        logger.error(f"Stored Procedure Error '{proc_name}': {e}")
        raise e
    finally:
        conn.close()
