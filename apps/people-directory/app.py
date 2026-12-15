import os
import sqlite3
from contextlib import contextmanager
from urllib.parse import urlparse

from flask import Flask, jsonify, redirect, render_template, request, url_for

app = Flask(__name__)

DATABASE_URL = os.environ.get("DATABASE_URL", "").strip()
SQLITE_PATH = os.environ.get("SQLITE_PATH", "/data/people.db")
IS_POSTGRES = DATABASE_URL.startswith(("postgres://", "postgresql://"))

if IS_POSTGRES:
    import psycopg
    from psycopg.rows import dict_row


def _placeholder() -> str:
    return "%s" if IS_POSTGRES else "?"


@contextmanager
def get_db():
    """Yield a database connection configured for PostgreSQL or SQLite."""
    if IS_POSTGRES:
        conn = psycopg.connect(DATABASE_URL, row_factory=dict_row)
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()
    else:
        os.makedirs(os.path.dirname(SQLITE_PATH) or ".", exist_ok=True)
        conn = sqlite3.connect(SQLITE_PATH)
        conn.row_factory = sqlite3.Row
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()


def init_db() -> None:
    """Create the people table if it does not already exist."""
    if IS_POSTGRES:
        ddl = """
        CREATE TABLE IF NOT EXISTS people (
            id SERIAL PRIMARY KEY,
            full_name TEXT NOT NULL,
            email TEXT NOT NULL UNIQUE,
            age INTEGER CHECK (age >= 0 AND age <= 150),
            address TEXT DEFAULT '',
            education TEXT DEFAULT '',
            created_at TIMESTAMPTZ DEFAULT NOW()
        );
        """
    else:
        ddl = """
        CREATE TABLE IF NOT EXISTS people (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            full_name TEXT NOT NULL,
            email TEXT NOT NULL UNIQUE,
            age INTEGER CHECK (age >= 0 AND age <= 150),
            address TEXT DEFAULT '',
            education TEXT DEFAULT '',
            created_at DATETIME DEFAULT CURRENT_TIMESTAMP
        );
        """
    with get_db() as conn:
        conn.execute(ddl)


def _validate_person(data: dict):
    """Validate and normalize person form/JSON fields."""
    full_name = (data.get("full_name") or "").strip()
    email = (data.get("email") or "").strip()
    address = (data.get("address") or "").strip()
    education = (data.get("education") or "").strip()
    raw_age = str(data.get("age") or "").strip()

    if not full_name or not email:
        return None, "Name and email are required."

    age = None
    if raw_age:
        try:
            age = int(raw_age)
        except ValueError:
            return None, "Age must be a whole number."
        if age < 0 or age > 150:
            return None, "Age must be between 0 and 150."

    return {
        "full_name": full_name,
        "email": email,
        "age": age,
        "address": address,
        "education": education,
    }, None


def _list_people(query: str = ""):
    p = _placeholder()
    with get_db() as conn:
        if query:
            like = f"%{query}%"
            op = "ILIKE" if IS_POSTGRES else "LIKE"
            sql = (
                f"SELECT id, full_name, email, age, address, education, created_at "
                f"FROM people WHERE full_name {op} {p} OR email {op} {p} "
                f"OR education {op} {p} OR address {op} {p} ORDER BY id DESC"
            )
            rows = conn.execute(sql, (like, like, like, like)).fetchall()
        else:
            rows = conn.execute(
                "SELECT id, full_name, email, age, address, education, created_at "
                "FROM people ORDER BY id DESC"
            ).fetchall()
    return [dict(r) for r in rows]


def _get_person(person_id: int):
    p = _placeholder()
    with get_db() as conn:
        row = conn.execute(
            f"SELECT id, full_name, email, age, address, education, created_at "
            f"FROM people WHERE id = {p}",
            (person_id,),
        ).fetchone()
    return dict(row) if row else None


def _insert_person(fields: dict):
    p = _placeholder()
    sql = (
        f"INSERT INTO people (full_name, email, age, address, education) "
        f"VALUES ({p}, {p}, {p}, {p}, {p})"
    )
    params = (
        fields["full_name"],
        fields["email"],
        fields["age"],
        fields["address"],
        fields["education"],
    )
    with get_db() as conn:
        if IS_POSTGRES:
            row = conn.execute(sql + " RETURNING id", params).fetchone()
            return row["id"]
        cur = conn.execute(sql, params)
        return cur.lastrowid


def _update_person(person_id: int, fields: dict) -> bool:
    p = _placeholder()
    sql = (
        f"UPDATE people SET full_name = {p}, email = {p}, age = {p}, "
        f"address = {p}, education = {p} WHERE id = {p}"
    )
    params = (
        fields["full_name"],
        fields["email"],
        fields["age"],
        fields["address"],
        fields["education"],
        person_id,
    )
    with get_db() as conn:
        cur = conn.execute(sql, params)
        return cur.rowcount > 0


def _delete_person(person_id: int) -> bool:
    p = _placeholder()
    with get_db() as conn:
        cur = conn.execute(f"DELETE FROM people WHERE id = {p}", (person_id,))
        return cur.rowcount > 0


def _db_summary() -> str:
    if IS_POSTGRES:
        parsed = urlparse(DATABASE_URL)
        return f"PostgreSQL ({parsed.hostname or 'postgres'})"
    return f"SQLite ({SQLITE_PATH})"


@app.route("/healthz")
def healthz():
    try:
        with get_db() as conn:
            conn.execute("SELECT 1").fetchone()
        return jsonify({"status": "ok", "database": _db_summary()}), 200
    except Exception as exc:
        return jsonify({"status": "error", "detail": str(exc)}), 500


@app.route("/", methods=["GET"])
def index():
    init_db()
    q = request.args.get("q", "").strip()
    edit_id = request.args.get("edit", type=int)
    error = request.args.get("error", "").strip()
    people = _list_people(q)
    edit_person = _get_person(edit_id) if edit_id else None
    return render_template(
        "index.html",
        people=people,
        query=q,
        edit_person=edit_person,
        error=error,
        db_backend=_db_summary(),
        pod_name=os.environ.get("HOSTNAME", "local"),
    )


@app.route("/people", methods=["POST"])
def create_person_form():
    init_db()
    fields, err = _validate_person(request.form)
    if err:
        return redirect(url_for("index", error=err))
    try:
        _insert_person(fields)
    except Exception as exc:
        return redirect(url_for("index", error=f"Could not save record: {exc}"))
    return redirect(url_for("index"))


@app.route("/people/<int:person_id>/update", methods=["POST"])
def update_person_form(person_id: int):
    init_db()
    fields, err = _validate_person(request.form)
    if err:
        return redirect(url_for("index", edit=person_id, error=err))
    try:
        _update_person(person_id, fields)
    except Exception as exc:
        return redirect(url_for("index", edit=person_id, error=f"Update failed: {exc}"))
    return redirect(url_for("index"))


@app.route("/people/<int:person_id>/delete", methods=["POST"])
def delete_person_form(person_id: int):
    init_db()
    _delete_person(person_id)
    return redirect(url_for("index"))


@app.route("/api/people", methods=["GET", "POST"])
def api_people():
    init_db()
    if request.method == "GET":
        q = request.args.get("q", "").strip()
        return jsonify(_list_people(q)), 200

    payload = request.get_json(silent=True) or {}
    fields, err = _validate_person(payload)
    if err:
        return jsonify({"error": err}), 400
    try:
        new_id = _insert_person(fields)
    except Exception as exc:
        return jsonify({"error": str(exc)}), 409
    return jsonify(_get_person(new_id)), 201


@app.route("/api/people/<int:person_id>", methods=["GET", "PUT", "DELETE"])
def api_person_detail(person_id: int):
    init_db()
    if request.method == "GET":
        person = _get_person(person_id)
        return (jsonify(person), 200) if person else (jsonify({"error": "Not found"}), 404)

    if request.method == "PUT":
        payload = request.get_json(silent=True) or {}
        fields, err = _validate_person(payload)
        if err:
            return jsonify({"error": err}), 400
        try:
            updated = _update_person(person_id, fields)
        except Exception as exc:
            return jsonify({"error": str(exc)}), 409
        if not updated:
            return jsonify({"error": "Not found"}), 404
        return jsonify(_get_person(person_id)), 200

    deleted = _delete_person(person_id)
    return ("", 204) if deleted else (jsonify({"error": "Not found"}), 404)


if __name__ == "__main__":
    init_db()
    port = int(os.environ.get("PORT", "8080"))
    app.run(host="0.0.0.0", port=port)
