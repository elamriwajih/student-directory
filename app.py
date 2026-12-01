"""Student Directory - CS353 Lab 10 mini-project.

A small Flask + SQLite application:
  * lists students (name, email)
  * adds a student through an HTML form
  * reads its page title from APP_TITLE (Kubernetes ConfigMap)
  * reads a sensitive value from SECRET_KEY (Kubernetes Secret) - never printed
  * stores its database at DB_PATH (default /data/students.db, a PVC mount)
"""
import os
import re
import sqlite3

from flask import Flask, flash, g, redirect, render_template, request, url_for

DEFAULT_DB_PATH = "/data/students.db"
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def create_app(test_config=None):
    app = Flask(__name__)
    app.config.update(
        APP_TITLE=os.environ.get("APP_TITLE", "Student Directory"),
        DB_PATH=os.environ.get("DB_PATH", DEFAULT_DB_PATH),
        # SECRET_KEY signs the session cookie used by flash messages.
        # It comes from a Kubernetes Secret; the fallback is for local dev only.
        SECRET_KEY=os.environ.get("SECRET_KEY", "dev-only-not-a-secret"),
        SECRET_FROM_ENV="SECRET_KEY" in os.environ,
    )
    if test_config:
        app.config.update(test_config)

    def get_db():
        if "db" not in g:
            path = app.config["DB_PATH"]
            os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
            g.db = sqlite3.connect(path)
            g.db.row_factory = sqlite3.Row
            # Create the table on every new connection so the app keeps
            # working if the file is removed (backup/restore exercise).
            g.db.execute(
                "CREATE TABLE IF NOT EXISTS students ("
                " id INTEGER PRIMARY KEY AUTOINCREMENT,"
                " name TEXT NOT NULL,"
                " email TEXT NOT NULL)"
            )
        return g.db

    @app.teardown_appcontext
    def close_db(_exc):
        db = g.pop("db", None)
        if db is not None:
            db.close()

    @app.route("/", methods=["GET"])
    def index():
        students = get_db().execute(
            "SELECT id, name, email FROM students ORDER BY id"
        ).fetchall()
        return render_template(
            "index.html",
            title=app.config["APP_TITLE"],
            students=students,
            secret_loaded=app.config["SECRET_FROM_ENV"],
            hostname=os.environ.get("HOSTNAME", "local"),
        )

    @app.route("/add", methods=["POST"])
    def add_student():
        name = request.form.get("name", "").strip()
        email = request.form.get("email", "").strip()
        if not name or not EMAIL_RE.match(email):
            flash("Please enter a name and a valid email address.", "error")
            return redirect(url_for("index"))
        db = get_db()
        db.execute("INSERT INTO students (name, email) VALUES (?, ?)", (name, email))
        db.commit()
        flash(f"Added {name}.", "ok")
        return redirect(url_for("index"))

    @app.route("/healthz")
    def healthz():
        get_db().execute("SELECT 1")
        return {"status": "ok"}

    return app


app = create_app()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
