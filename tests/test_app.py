import pytest

from app import create_app


@pytest.fixture
def client(tmp_path):
    app = create_app({"TESTING": True, "DB_PATH": str(tmp_path / "students.db"),
                      "APP_TITLE": "Test Directory"})
    return app.test_client()


def test_index_shows_title_and_empty_list(client):
    resp = client.get("/")
    assert resp.status_code == 200
    assert b"Test Directory" in resp.data
    assert b"No students yet" in resp.data


def test_add_student_is_listed(client):
    resp = client.post("/add", data={"name": "Sara", "email": "sara@school.tn"},
                       follow_redirects=True)
    assert resp.status_code == 200
    assert b"Sara" in resp.data and b"sara@school.tn" in resp.data


def test_invalid_email_rejected(client):
    resp = client.post("/add", data={"name": "Bad", "email": "not-an-email"},
                       follow_redirects=True)
    assert b"valid email" in resp.data
    assert b"not-an-email" not in resp.data


def test_healthz(client):
    assert client.get("/healthz").get_json() == {"status": "ok"}


def test_data_persists_in_db_file(tmp_path):
    db = str(tmp_path / "students.db")
    create_app({"DB_PATH": db}).test_client().post(
        "/add", data={"name": "Ahmed", "email": "ahmed@school.tn"})
    # a brand-new app instance (like a new Pod) reads the same file
    resp = create_app({"DB_PATH": db}).test_client().get("/")
    assert b"Ahmed" in resp.data
