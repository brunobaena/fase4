import importlib.util
import logging
import sys
from pathlib import Path
from unittest.mock import Mock

import dotenv
import psycopg2
import pytest
import requests
from flask_wtf.csrf import generate_csrf
from psycopg2 import pool


@pytest.fixture
def service(monkeypatch):
    mock_pool = Mock()
    root_logger = logging.getLogger()
    original_level = root_logger.level
    path = Path(__file__).resolve().parents[1] / "app.py"
    spec = importlib.util.spec_from_file_location("app", path)
    module = importlib.util.module_from_spec(spec)
    with monkeypatch.context() as startup:
        startup.setenv("DATABASE_URL", "postgres://example.test/flags")
        startup.setenv("AUTH_SERVICE_URL", "http://auth.test")
        startup.setattr(dotenv, "load_dotenv", lambda: False)
        startup.setattr(pool, "SimpleConnectionPool", lambda *args, **kwargs: mock_pool)
        startup.setitem(sys.modules, spec.name, module)
        spec.loader.exec_module(module)
    monkeypatch.setattr(requests, "get", Mock(return_value=Mock(status_code=200)))
    module.app.config.update(TESTING=True)
    yield module
    root_logger.removeHandler(module.console)
    root_logger.setLevel(original_level)


@pytest.mark.parametrize(
    ("method", "path", "body", "status"),
    [
        ("POST", "/flags", {"name": "demo\nsegunda linha"}, 201),
        ("PUT", "/flags/demo", {"is_enabled": True}, 200),
        ("DELETE", "/flags/demo", None, 204),
    ],
)
def test_flag_mutations_use_bearer_and_log_only_the_action(service, caplog, method, path, body, status):
    connection = service.pool.getconn.return_value
    cursor = connection.cursor.return_value
    cursor.rowcount = 1
    cursor.fetchone.return_value = {"name": "demo", "is_enabled": True}
    caplog.set_level(logging.INFO, logger=service.__name__)

    response = service.app.test_client().open(
        path, method=method, json=body, headers={"Authorization": "bearer test-token"}
    )

    assert response.status_code == status
    service.requests.get.assert_called_once_with(
        "http://auth.test/validate", headers={"Authorization": "Bearer test-token"}, timeout=3
    )
    connection.commit.assert_called_once()
    if method == "POST":
        assert cursor.execute.call_args.args[1][0] == body["name"]
    messages = [record.getMessage() for record in caplog.records if record.name == service.__name__]
    assert messages == [{
        "POST": "Flag criada com sucesso.",
        "PUT": "Flag atualizada com sucesso.",
        "DELETE": "Flag deletada com sucesso.",
    }[method]]


@pytest.mark.parametrize("authorization", [None, "Basic test-token", "Bearer"])
def test_cookie_does_not_authenticate_flag_mutation(service, authorization):
    client = service.app.test_client()
    client.set_cookie("session", "browser-session-placeholder")
    headers = {"Authorization": authorization} if authorization else {}

    response = client.post("/flags", json={"name": "demo"}, headers=headers)

    assert response.status_code == 401
    service.requests.get.assert_not_called()
    service.pool.getconn.assert_not_called()


def test_non_bearer_mutation_requires_csrf(service):
    service.app.add_url_rule("/browser-write", methods=["POST"], view_func=lambda: ("", 204))
    service.app.add_url_rule("/test-csrf-token", view_func=generate_csrf)
    client = service.app.test_client()

    assert client.post("/browser-write").status_code == 403
    service.app.config["SECRET_KEY"] = "test-session-key"
    assert client.post("/browser-write").status_code == 400
    token = client.get("/test-csrf-token").get_data(as_text=True)
    assert client.post("/browser-write", headers={"X-CSRFToken": token}).status_code == 204
    assert client.get("/health").get_json() == {"status": "ok"}


@pytest.mark.parametrize(
    ("method", "body"), [("GET", None), ("PUT", {"is_enabled": True}), ("DELETE", None)]
)
def test_error_logs_omit_request_flag_name(service, caplog, method, body):
    connection = service.pool.getconn.return_value
    connection.cursor.return_value.execute.side_effect = psycopg2.Error("storage unavailable")

    response = service.app.test_client().open(
        "/flags/request-flag-name", method=method, json=body, headers={"Authorization": "Bearer test-token"}
    )

    assert response.status_code == 500
    assert "storage unavailable" in caplog.text
    assert "request-flag-name" not in caplog.text


def test_duplicate_flag_log_omits_request_flag_name(service, caplog):
    connection = service.pool.getconn.return_value
    connection.cursor.return_value.execute.side_effect = psycopg2.IntegrityError()

    response = service.app.test_client().post(
        "/flags", json={"name": "request-flag-name"}, headers={"Authorization": "Bearer test-token"}
    )

    assert response.status_code == 409
    connection.rollback.assert_called_once()
    assert "Tentativa de criar flag duplicada." in caplog.text
    assert "request-flag-name" not in caplog.text
