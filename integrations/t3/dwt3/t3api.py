"""T3 Code's authenticated HTTP API: pairing once, then opening a thread with a prompt.

Same surface the t3code-extensions project uses (its docs/DECISIONS.md #6): `/oauth/token` (RFC 8693 exchange of a
pairing token), `/api/orchestration/snapshot` and `/api/orchestration/dispatch` (`thread.create`, `thread.turn.start`).
"""
from datetime import datetime, timedelta, timezone
import json
import os
import urllib.error
import urllib.parse
import urllib.request
import uuid

DEFAULT_URL = os.environ.get("T3CODE_URL", "http://127.0.0.1:%s" % os.environ.get("T3CODE_PORT", "3773"))
GRANT_TYPE = "urn:ietf:params:oauth:grant-type:token-exchange"
ACCESS_TOKEN_TYPE = "urn:ietf:params:oauth:token-type:access_token"
BOOTSTRAP_TOKEN_TYPE = "urn:t3:params:oauth:token-type:environment-bootstrap"
SCOPES = "orchestration:read orchestration:operate"


class T3Error(Exception):
    def __init__(self, message, repair=False):
        super().__init__(message)
        self.repair = repair  # The stored credential is missing, expired or rejected: pair again.


def _now():
    return datetime.now(timezone.utc)


def _iso(value):
    return value.isoformat().replace("+00:00", "Z")


def parse_pairing(text):
    """A full pairing URL (token in the fragment, `/pair#token=…`) or a bare token → (token, origin or None)."""
    text = (text or "").strip()
    if not text:
        raise T3Error("Falta el enlace de vinculación")
    if not text.lower().startswith(("http://", "https://")):
        return text, None
    parsed = urllib.parse.urlsplit(text)
    token = urllib.parse.parse_qs(parsed.fragment).get("token") or urllib.parse.parse_qs(parsed.query).get("token")
    if not token or not token[0].strip():
        raise T3Error("Ese enlace no lleva el código de vinculación (la parte tras #)")
    return token[0].strip(), "%s://%s" % (parsed.scheme, parsed.netloc)


def _http(method, url, body=None, headers=None, timeout=8):
    data = None
    headers = dict(headers or {})
    if isinstance(body, dict) and headers.get("content-type") == "application/x-www-form-urlencoded":
        data = urllib.parse.urlencode(body).encode()
    elif body is not None:
        data = json.dumps(body).encode()
        headers.setdefault("content-type", "application/json")
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            raw = response.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as error:
        detail = error.read()[:200].decode("utf-8", "replace")
        raise T3Error("T3 respondió %s: %s" % (error.code, detail), repair=error.code in (401, 403)) from None
    except (urllib.error.URLError, OSError, ValueError) as error:
        raise T3Error("No se pudo hablar con T3 (%s)" % getattr(error, "reason", error)) from None


def descriptor(base_url=DEFAULT_URL):
    try:
        return _http("GET", base_url.rstrip("/") + "/.well-known/t3/environment", timeout=2)
    except T3Error:
        return None


def pair(text, base_url=DEFAULT_URL):
    token, origin = parse_pairing(text)
    base = origin or base_url
    result = _http("POST", base.rstrip("/") + "/oauth/token", {
        "grant_type": GRANT_TYPE, "subject_token": token, "subject_token_type": BOOTSTRAP_TOKEN_TYPE,
        "requested_token_type": ACCESS_TOKEN_TYPE, "scope": SCOPES, "client_label": "Deep Work",
        "client_device_type": "bot", "client_os": "darwin",
    }, {"content-type": "application/x-www-form-urlencoded"})
    if not result.get("access_token"):
        raise T3Error("T3 no devolvió credencial")
    expires = result.get("expires_in")
    return {
        "url": base, "accessToken": result["access_token"], "tokenType": result.get("token_type") or "Bearer",
        "scope": result.get("scope", SCOPES),
        "expiresAt": _iso(_now() + timedelta(seconds=expires)) if isinstance(expires, (int, float)) else None,
        "pairedAt": _iso(_now()),
    }


def expired(credential):
    stamp = (credential or {}).get("expiresAt")
    if not stamp:
        return False
    try:
        return datetime.fromisoformat(stamp.replace("Z", "+00:00")) <= _now()
    except ValueError:
        return True


class Client:
    def __init__(self, credential):
        if not credential:
            raise T3Error("Deep Work aún no está vinculado con T3", repair=True)
        if expired(credential):
            raise T3Error("La vinculación con T3 caducó", repair=True)
        self.credential = credential

    def _request(self, method, path, body=None):
        auth = "%s %s" % (self.credential.get("tokenType") or "Bearer", self.credential["accessToken"])
        return _http(method, self.credential["url"].rstrip("/") + path, body, {"authorization": auth})

    def projects(self):
        snapshot = self._request("GET", "/api/orchestration/snapshot")
        projects = snapshot.get("projects", [])
        return list(projects.values()) if isinstance(projects, dict) else list(projects)

    def project_for_path(self, path):
        target = str(path).rstrip("/")
        for project in self.projects():
            root = project.get("workspaceRoot") or project.get("cwd")
            if isinstance(root, str) and root.rstrip("/") == target and not project.get("deletedAt"):
                return project
        raise T3Error("T3 no tiene un proyecto en %s" % target)

    def create_thread(self, thread_id, project_id, title, model, runtime_mode="full-access", command_id=None):
        """``command_id``: reuse it on a retry; T3 keeps one receipt per command id."""
        self._request("POST", "/api/orchestration/dispatch", {
            "type": "thread.create", "commandId": command_id or str(uuid.uuid4()), "threadId": thread_id, "projectId": project_id,
            "title": title, "modelSelection": model, "runtimeMode": runtime_mode, "interactionMode": "default",
            "branch": None, "worktreePath": None, "createdAt": _iso(_now()),
        })

    def start_turn(self, thread_id, prompt, model, runtime_mode="full-access", command_id=None, message_id=None):
        self._request("POST", "/api/orchestration/dispatch", {
            "type": "thread.turn.start", "commandId": command_id or str(uuid.uuid4()), "threadId": thread_id,
            "message": {"messageId": message_id or str(uuid.uuid4()), "role": "user", "text": prompt, "attachments": []},
            "modelSelection": model, "runtimeMode": runtime_mode, "interactionMode": "default",
            "createdAt": _iso(_now()),
        })
