"""Deep Work ↔ T3 bridge: control channel, store, T3 API, bridge rules, panel server, report and T3 activity."""
from datetime import datetime, timedelta, timezone, date
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import sqlite3
import stat
import tempfile
from unittest import mock
import threading
import time
import unittest
import urllib.error
import urllib.request

from dwt3 import activity, control, report, server, store, t3api
from dwt3.bridge import Bridge, BridgeError, merge_note, NOTE_MARK

NOW = datetime(2026, 11, 20, 18, 0, tzinfo=timezone.utc)


def iso(value):
    return value.isoformat().replace("+00:00", "Z")


class FakeDeepWork:
    """Same answers as the app's focus operations, in memory."""

    def __init__(self):
        self.active = None
        self.records = {}
        self.calls = []
        self.tasks_list = [{"id": "notion:1", "title": "Práctica 4", "project": "Universidad", "origin": "notion",
                            "originID": "1", "url": "", "estimateMinutes": 90, "today": True}]

    def finished(self, session_id, minutes, ended, objective="Informe", note=""):
        started = ended - timedelta(minutes=minutes)
        self.records[session_id] = {"id": session_id, "objective": objective, "kind": "deep", "startedAt": iso(started),
                                    "endedAt": iso(ended), "elapsedMs": minutes * 60000, "note": note, "tasks": [],
                                    "version": "v1", "segments": [{"start": iso(started), "end": iso(ended)}]}
        return self.records[session_id]

    def status(self):
        last = max((item for item in self.records.values() if item.get("endedAt")), key=lambda item: item["endedAt"], default=None)
        return {"ok": True, "focus": {"active": self.active, "lastFinished": last, "organizer": True}}

    def tasks(self):
        return {"ok": True, "tasks": self.tasks_list}

    def sync(self):
        self.calls.append(("sync",))
        return {"ok": True, "sync": {"syncedAt": iso(NOW), "tasks": len(self.tasks_list), "localError": None,
                                     "origins": [{"name": "Notion · Tienda", "status": "error", "note": "HTTP 502"},
                                                 {"name": "Todoist", "status": "ok"}]}}

    def start(self, minutes, objective="", kind="deep", task=None):
        self.calls.append(("start", minutes, objective, kind, task))
        if self.active:
            return {"ok": False, "error": "busy"}
        chosen = next((item for item in self.tasks_list if item["id"] == task), None)
        if task and not chosen:
            return {"ok": False, "error": "unknown_task"}
        self.active = {"id": "S-NEW", "phase": "running", "kind": kind, "mode": "timer", "objective": objective or (chosen or {}).get("title", "Deep work"),
                       "startedAt": iso(NOW), "targetMs": minutes * 60000, "elapsedMs": 0, "remainingMs": minutes * 60000, "task": chosen}
        return {"ok": True, "focus": self.status()["focus"]}

    def pause(self):
        return {"ok": True, "focus": self.status()["focus"]}

    resume = pause

    def finish(self):
        if not self.active:
            return {"ok": False, "error": "invalid_state"}
        self.finished(self.active["id"], 50, NOW, self.active["objective"])
        self.active = None
        return {"ok": True, "focus": self.status()["focus"]}

    def sessions(self, start, end):
        """Like Deep Work: sessions whose start falls in [start, end)."""
        low, high = report.parse(start), report.parse(end)
        listed = [item for item in self.records.values() if low <= report.parse(item["startedAt"]) < high]
        return {"ok": True, "sessions": sorted(listed, key=lambda item: item["startedAt"])}

    def read(self, session_id):
        record = self.records.get(session_id)
        return {"ok": True, "record": record} if record else {"ok": False, "error": "unavailable"}  # As Swift answers.

    def call(self, operation, **fields):
        self.calls.append((operation, fields))
        if operation.startswith("focus_"):
            if fields.get("id") and (self.active or {}).get("id") != fields["id"]:
                return {"ok": False, "error": "stale_session"}
            return getattr(self, operation[len("focus_"):])()
        record = self.records[fields["id"]]
        if fields["version"] != record["version"]:
            return {"ok": False, "error": "conflict"}
        record.update(note=fields["note"], version="v2")
        return {"ok": True, "record": record}


class FakeClient:
    """T3 through its CLI: threads with their messages (a turn's reference travels in its prompt)."""
    threads, created, opened, fail, fail_turn = {}, [], [], None, None

    def __init__(self):
        if FakeClient.fail:
            raise FakeClient.fail

    @staticmethod
    def _turn(thread_id, prompt, path):
        if FakeClient.fail_turn:
            error, FakeClient.fail_turn = FakeClient.fail_turn, None
            raise error
        FakeClient.threads[thread_id]["messages"].append(prompt)
        FakeClient.opened.append({"thread": thread_id, "path": path, "prompt": prompt,
                                  "command": prompt.rsplit("Ref. del cierre: ", 1)[-1]})

    def find_thread(self, path, title, since):
        found = next((key for key, item in FakeClient.threads.items()
                      if item["title"] == title and item["createdAt"] >= report.parse(since)), None)
        return {"threadId": found, "link": "https://app.t3.codes/threads/env/" + found} if found else None

    def start_thread(self, path, title, prompt, model=None):
        thread_id = "th-%d" % (len(FakeClient.threads) + 1)
        FakeClient.threads[thread_id] = {"title": title, "createdAt": NOW, "messages": []}
        FakeClient.created.append({"thread": thread_id, "path": path, "title": title, "model": model})
        self._turn(thread_id, prompt, path)  # A failure here leaves the thread created without its turn.
        return {"threadId": thread_id, "link": "https://app.t3.codes/threads/env/" + thread_id}

    def send(self, thread_id, prompt):
        self._turn(thread_id, prompt, None)

    def has_message(self, thread_id, marker):
        return any(marker in item for item in FakeClient.threads.get(thread_id, {}).get("messages", []))


class Base(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.store = store.Store(Path(self.folder.name) / "home")
        self.app = FakeDeepWork()
        FakeClient.threads, FakeClient.opened, FakeClient.created, FakeClient.fail, FakeClient.fail_turn = {}, [], [], None, None
        self.receipts = Path(self.folder.name) / "t3.sqlite"
        db = sqlite3.connect(self.receipts)
        db.executescript("CREATE TABLE orchestration_v2_command_receipts (command_id, status);"
                         "CREATE TABLE orchestration_command_receipts (command_id, status);")
        db.close()
        self.now = NOW
        self.notified = []
        patcher = mock.patch.object(t3api, "descriptor", return_value={"environmentId": "env"})  # Never the real T3.
        patcher.start()
        self.addCleanup(patcher.stop)
        self.bridge = Bridge(self.app, self.store, "/opt/deep-work-t3", FakeClient, clock=lambda: self.now,
                             database=self.receipts, notify=lambda *message: self.notified.append(message))

    def complete(self, session_id, result, **options):
        """The closing skill's step, with the stretches fingerprint close-info would have given (unless set)."""
        if isinstance(result, dict) and "segmentsKey" not in result and session_id in self.app.records:
            record = self.app.records[session_id]
            segments = record.get("segments") or [{"start": record["startedAt"], "end": record["endedAt"]}]
            result = dict(result, segmentsKey=report.segments_key(segments))
        return self.bridge.complete(session_id, result, **options)

    def accept(self, command_id):
        db = sqlite3.connect(self.receipts)
        db.execute("INSERT INTO orchestration_command_receipts VALUES (?, 'accepted')", (command_id,))
        db.commit()
        db.close()


class ControlChannel(unittest.TestCase):
    def test_request_roundtrip_and_withdraw_on_timeout(self):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder) / "control"
            directory.mkdir(mode=0o700)
            os.chmod(directory, 0o700)
            endpoint = directory / "endpoint.json"
            endpoint.write_text(json.dumps({"pid": os.getpid(), "token": "secret"}))
            os.chmod(endpoint, 0o600)
            seen = []

            def app():
                for _ in range(200):
                    for request in directory.glob("*.request"):
                        processing = request.with_suffix(".processing")
                        os.rename(request, processing)
                        seen.append(json.loads(processing.read_text()))
                        response = request.with_suffix(".response")
                        response.write_text(json.dumps({"ok": True, "focus": {"active": None}}))
                        os.chmod(response, 0o600)
                        processing.unlink()
                        return
                    threading.Event().wait(0.01)
            thread = threading.Thread(target=app)
            thread.start()
            answer = control.DeepWork(directory, timeout=3).status()
            thread.join()
            self.assertEqual(answer["focus"], {"active": None})
            self.assertEqual(seen[0], {"operation": "focus_status", "token": "secret"})
            with self.assertRaises(control.ControlError) as caught:
                control.request({"operation": "focus_status"}, directory, timeout=0.1)
            self.assertNotIsInstance(caught.exception, control.ControlTimeout)
            self.assertEqual(list(directory.glob("*.request")), [])

    def test_tasks_are_sent_as_one_block_even_with_a_single_task(self):
        for chosen, ids in [("a", ["a"]), (["a", "b"], ["a", "b"])]:
            with mock.patch.object(control, "request", return_value={"ok": True}) as sent:
                control.DeepWork("/x").start(45, task=chosen)
            sent.assert_called_once()
            self.assertEqual(sent.call_args.args[0], {"operation": "focus_start_block", "minutes": 45,
                                                     "objective": "", "kind": "deep", "tasks": ids})

    def test_sync_waits_for_the_read_longer_than_other_calls(self):
        with mock.patch.object(control, "request", return_value={"ok": True}) as sent:
            control.DeepWork("/x", timeout=10).sync()
        self.assertEqual(sent.call_args.args[0], {"operation": "focus_sync"})
        self.assertGreaterEqual(sent.call_args.args[2], 180)

    def test_rejects_missing_or_shared_directory(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaises(control.ControlError):
                control.request({}, Path(folder) / "missing")
            os.chmod(folder, 0o755)
            with self.assertRaises(control.ControlError):
                control.request({}, folder)


class StoreRules(Base):
    def test_close_claim_is_exclusive_and_files_are_private(self):
        self.assertIsNotNone(self.store.set_close("S1", "launched", expect=(None, "pending")))
        self.assertIsNone(self.store.set_close("S1", "launched", expect=(None, "pending")))
        self.assertEqual(stat.S_IMODE(self.store.path.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.store.home.stat().st_mode), 0o700)
        self.assertEqual(self.store.settings()["minCloseMinutes"], 10)

    def test_damaged_state_is_kept_aside(self):
        self.store.home.mkdir(parents=True)
        self.store.path.write_text("{roto")
        self.assertEqual(self.store.read()["sessions"], {})
        self.assertTrue(self.store.path.with_suffix(".damaged.json").exists())


class T3Cli(unittest.TestCase):
    """The client drives T3's `t3` command: arguments, the prompt on stdin, and its JSON answers."""

    def client(self, answers, code=0):
        calls = []

        def run(args, input=None, **options):
            calls.append((args, input))
            out = answers.pop(0) if answers else None
            return mock.Mock(returncode=code, stdout=json.dumps(out), stderr="Error: project not found")
        return t3api.Client(cli="/x/t3", run=run), calls

    def test_start_find_send_and_check_a_thread(self):
        listed = [{"threadId": "old", "title": "Cierre", "createdAt": "2026-11-20T17:59:59.900Z"},
                  {"threadId": "new", "title": "Cierre", "createdAt": "2026-11-20T18:00:00.250Z"}]
        client, calls = self.client([{"threadId": "th-1", "runId": "r", "link": "https://app.t3.codes/threads/e/th-1"}, listed, None,
                                     {"thread": {}, "messages": [{"role": "user", "text": "hola\nRef. del cierre: c1"}]}])
        model = {"instanceId": "claudeAgent", "model": "claude-opus-5-5", "options": {"effort": "high"}}
        self.assertEqual(client.start_thread("/p", "Cierre", "hola", model), {"threadId": "th-1", "link": "https://app.t3.codes/threads/e/th-1"})
        self.assertEqual(calls[0], (["/x/t3", "thread", "start", "/p", "-", "--title", "Cierre", "--provider", "claudeAgent",
                                     "--model", "claude-opus-5-5", "--option", "effort=high", "--json"], "hola"))
        # Times compare as times (T3 writes milliseconds): only the thread created since the first attempt.
        self.assertEqual(client.find_thread("/p", "Cierre", "2026-11-20T18:00:00Z")["threadId"], "new")
        self.assertEqual(t3api.thread_link("env 1", "th/2"), "https://app.t3.codes/threads/env%201/th%2F2")
        client.send("th-1", "otra")
        self.assertEqual(calls[2], (["/x/t3", "thread", "send", "th-1", "-", "--json"], "otra"))
        self.assertTrue(client.has_message("th-1", "c1"))

    def test_failures_say_whether_t3_is_closed(self):
        client, _ = self.client([], code=1)
        with mock.patch.object(t3api, "descriptor", return_value=None):
            with self.assertRaises(t3api.T3Error) as caught:
                client.send("th", "x")
        self.assertTrue(caught.exception.unavailable)
        with mock.patch.object(t3api, "descriptor", return_value={"environmentId": "e"}):
            with self.assertRaises(t3api.T3Error) as caught:
                client.send("th", "x")
        self.assertFalse(caught.exception.unavailable)
        self.assertIn("project not found", str(caught.exception))
        with mock.patch.object(t3api, "cli_path", return_value=None), self.assertRaises(t3api.T3Error) as caught:
            t3api.Client()
        self.assertTrue(caught.exception.unavailable)


class BridgeRules(Base):
    def test_start_validates_and_records_project_and_origin(self):
        for bad in ({"minutes": 0}, {"minutes": 60, "kind": "x"}, {"minutes": 60, "objective": "x" * 181}, {"minutes": True}):
            with self.assertRaises(BridgeError):
                self.bridge.start(**bad)
        self.assertEqual(self.app.calls, [])
        self.bridge.start(60, task="notion:1", origin="t3")
        self.assertEqual(self.store.session("S-NEW"), {"project": "Universidad", "startedFrom": "t3"})
        with self.assertRaises(BridgeError) as caught:
            self.bridge.start(30)
        self.assertEqual((caught.exception.code, caught.exception.status), ("busy", 409))

    def test_start_keeps_the_order_and_sends_one_request_for_the_whole_block(self):
        for invalid in ([], ["a", ""], ["a", None], ["a"] * 31):
            with self.assertRaises(BridgeError):
                self.bridge.start(30, task=invalid)
        self.assertEqual(self.app.calls, [])
        with mock.patch.object(self.app, "start", return_value={"ok": True, "focus": {"active": {"id": "S"}}}) as start:
            self.bridge.start(30, task=["b", "a", "b"])
            start.assert_called_once_with(30, "", "deep", ["b", "a"])

    def test_sync_returns_the_apps_read_with_errors_per_origin(self):
        value = self.bridge.sync()
        self.assertEqual(self.app.calls, [("sync",)])
        self.assertEqual((value["tasks"], [item["status"] for item in value["origins"]]), (1, ["error", "ok"]))
        # An app from before this operation answers it like any unknown history request.
        self.app.sync = lambda: {"ok": False, "error": "invalid_fields"}
        with self.assertRaises(BridgeError) as caught:
            self.bridge.sync()
        self.assertEqual(caught.exception.code, "outdated_app")
        self.app.sync = lambda: {"ok": False, "error": "no_organizer"}
        with self.assertRaises(BridgeError) as caught:
            self.bridge.sync()
        self.assertEqual((caught.exception.code, caught.exception.status), ("no_organizer", 409))

    def test_outdated_app_is_named(self):
        self.app.status = lambda: {"ok": False, "error": "invalid_fields"}
        with self.assertRaises(BridgeError) as caught:
            self.bridge.status()
        self.assertEqual(caught.exception.code, "outdated_app")

    def test_finishing_opens_one_closing_thread(self):
        self.app.start(60, "Informe")
        self.bridge.control("finish")
        self.assertEqual(len(FakeClient.opened), 1)
        opened = FakeClient.opened[0]
        self.assertEqual(opened["path"], self.store.settings()["closeProjectPath"])
        self.assertTrue(FakeClient.created[0]["title"].startswith("Cierre de foco · Informe · "))
        self.assertIn("deep-work-foco", opened["prompt"])
        self.assertIn("/opt/deep-work-t3 close-info S-NEW", opened["prompt"])
        self.assertIn("visto bueno", opened["prompt"])
        self.assertNotIn("Informe", opened["prompt"])  # Titles are data: only fixed instructions and the id.
        self.assertEqual(self.store.session("S-NEW")["close"]["status"], "launched")
        self.bridge._seen_finished = None
        self.bridge.tick()
        self.bridge.auto_close("S-NEW")
        with self.assertRaises(BridgeError) as caught:
            self.bridge.launch_close("S-NEW")
        self.assertEqual(caught.exception.code, "already_closed")
        self.assertEqual((len(FakeClient.opened), len(FakeClient.created)), (1, 1))

    def test_retry_after_a_failed_start_reuses_the_thread(self):
        self.app.finished("S1", 60, NOW)
        # T3 created the thread but the command failed before the first turn went through.
        FakeClient.fail_turn = t3api.T3Error("T3: tiempo agotado")
        with self.assertRaises(BridgeError):
            self.bridge.launch_close("S1")
        close = self.store.session("S1")["close"]
        self.assertEqual((close["status"], close.get("threadId"), close["stage"]), ("failed", None, "creating"))
        self.bridge.launch_close("S1")
        self.assertEqual(len(FakeClient.created), 1)  # Found by its title, not started again.
        self.assertEqual([item["thread"] for item in FakeClient.opened], ["th-1"])
        self.assertEqual(self.store.session("S1")["close"]["threadId"], "th-1")

    def test_interrupted_launch_is_retryable_and_never_repeats_a_turn(self):
        self.app.finished("S1", 60, NOW)
        # The process died after T3 got the turn but before the bridge saved «launched».
        FakeClient.threads["th"] = {"title": "Cierre", "createdAt": NOW, "messages": ["…\nRef. del cierre: c2"]}
        self.store.set_close("S1", "launching", threadId="th", stage="created", turnCommand="c2", startedAt=iso(NOW),
                             sessionEndedAt=self.app.records["S1"]["endedAt"])
        self.assertEqual(self.bridge.closings()[0]["close"]["status"], "launching")
        with self.assertRaises(BridgeError):
            self.bridge.launch_close("S1")
        self.now = NOW + timedelta(minutes=3)
        row = self.bridge.closings()[0]
        self.assertEqual((row["close"]["status"], row["close"]["error"]), ("failed", "se interrumpió al abrir el hilo"))
        self.assertEqual(self.bridge.launch_close("S1")["close"]["status"], "launched")
        self.assertEqual((FakeClient.created, FakeClient.opened), ([], []))  # Neither a new thread nor a second turn.
        # Not delivered: the retry sends it, with the same reference.
        self.store.set_close("S1", "launching", threadId="th", stage="created", turnCommand="c3", startedAt=iso(NOW))
        self.bridge.launch_close("S1")
        self.assertEqual([(item["thread"], item["command"]) for item in FakeClient.opened], [("th", "c3")])

    def test_resumed_session_reopens_its_closing_in_the_same_thread(self):
        self.app.finished("S1", 60, NOW - timedelta(minutes=15))
        self.bridge.launch_close("S1")
        first_end = self.app.records["S1"]["endedAt"]
        self.complete("S1", {"summary": "Informe.", "projects": [{"project": "Universidad", "minutes": 60}],
                                    "sessionEndedAt": first_end})
        self.store.patch_session("S1", project="T3 Code")
        # Resumed and finished again 10 minutes later.
        self.app.records["S1"].update(endedAt=iso(NOW), elapsedMs=70 * 60000)
        self.app.records["S1"]["segments"].append({"start": iso(NOW - timedelta(minutes=10)), "end": iso(NOW)})
        # The earlier proposal (reviewed for the first end) can no longer be written.
        with self.assertRaises(BridgeError) as caught:
            self.complete("S1", {"summary": "Informe.", "projects": [{"project": "Universidad", "minutes": 60}],
                                        "sessionEndedAt": first_end}, check=True)
        self.assertEqual(caught.exception.code, "stale_close")  # Not «invalid_result»: the session changed first.
        # Two triggers that read the old closing: only the first claim wins.
        old = self.store.session("S1")["close"]
        self.store.set_close("S1", "done", **{k: v for k, v in old.items() if k != "status"}, note="changed")
        self.assertIsNone(self.store.set_close("S1", "launching", expect=("done",), unchanged=old))
        self.store.set_close("S1", "done", **{k: v for k, v in old.items() if k != "status"})
        row = self.bridge.closings()[0]
        self.assertEqual((row["close"]["status"], row["close"]["extended"]), ("pending", True))
        week = report.week(self.app, self.store, NOW.date())
        self.assertEqual({item["project"]: item["minutes"] for item in week["byProject"]}, {"Universidad": 60, "T3 Code": 10})
        self.assertEqual((week["attributionSources"], week["closes"]["pending"]), ({"cierre parcial": 1}, 1))
        self.bridge.auto_close("S1")
        self.assertEqual(len(FakeClient.created), 1)
        self.assertEqual(len(FakeClient.opened), 2)
        self.assertEqual(FakeClient.opened[1]["thread"], FakeClient.opened[0]["thread"])
        self.assertIn("se reanudó", FakeClient.opened[1]["prompt"])
        self.assertNotEqual(FakeClient.opened[1]["command"], FakeClient.opened[0]["command"])
        self.complete("S1", {"summary": "Informe y T3.", "projects": [{"project": "Universidad", "minutes": 60},
                                                                            {"project": "T3 Code", "minutes": 10}],
                                    "sessionEndedAt": iso(NOW)})
        self.assertEqual(self.bridge.closings()[0]["close"]["status"], "done")
        self.assertEqual(report.week(self.app, self.store, NOW.date())["attributionSources"], {"cierre": 1})

    def test_turn_is_tied_to_the_end_it_was_written_for(self):
        self.app.finished("S1", 60, NOW - timedelta(minutes=15))
        old_end = self.app.records["S1"]["endedAt"]
        # T3 got a turn for the first end, the bridge died, and the session was resumed and finished again.
        FakeClient.threads["th"] = {"title": "Cierre", "createdAt": NOW, "messages": ["…\nRef. del cierre: c2"]}
        self.store.set_close("S1", "launching", threadId="th", stage="created", turnCommand="c2", turnFor=old_end,
                             startedAt=iso(NOW - timedelta(minutes=10)))
        self.app.records["S1"].update(endedAt=iso(NOW), elapsedMs=70 * 60000)
        close = self.bridge.launch_close("S1")["close"]
        self.assertEqual(len(FakeClient.opened), 1)  # A new turn for the new end, not the delivered old one.
        self.assertNotEqual(FakeClient.opened[0]["command"], "c2")
        self.assertEqual(close["turnFor"], iso(NOW))

    def test_failed_closing_run_offers_a_retry_in_the_same_thread(self):
        self.app.finished("S1", 60, NOW)
        thread = self.bridge.launch_close("S1")["close"]["threadId"]
        db = sqlite3.connect(self.receipts)
        db.execute("CREATE TABLE orchestration_v2_projection_runs (thread_id, ordinal, status, requested_at)")
        db.execute("INSERT INTO orchestration_v2_projection_runs VALUES (?, 1, 'failed', ?)",
                   (thread, activity.utc(iso(NOW + timedelta(seconds=5)))))
        db.commit()
        db.close()
        # The run was registered before the bridge noted «launched»: still found, by the time the turn was sent.
        close = self.store.session("S1")["close"]
        self.store.set_close("S1", "launched", **dict({k: v for k, v in close.items() if k != "status"},
                                                       launchedAt=iso(NOW + timedelta(minutes=1))))
        row = self.bridge.closings()[0]
        self.assertEqual((row["close"]["status"], row["close"]["error"]), ("failed", "el agente del cierre se detuvo en T3"))
        self.bridge.auto_close("S1")  # Never retried on its own: Ángel decides.
        self.assertEqual(len(FakeClient.opened), 1)
        self.bridge.launch_close("S1")
        self.assertEqual((len(FakeClient.created), len(FakeClient.opened)), (1, 2))
        self.assertEqual(FakeClient.opened[1]["thread"], thread)

    def test_panel_controls_name_the_session_they_show(self):
        self.app.start(30, "B")
        with self.assertRaises(BridgeError) as caught:
            self.bridge.control("finish", "A")
        self.assertEqual(caught.exception.code, "stale_session")
        self.assertIsNotNone(self.app.active)
        self.bridge.control("finish", "S-NEW")
        self.assertIsNone(self.app.active)

    def test_watcher_skips_short_old_or_disabled(self):
        self.app.finished("SHORT", 5, NOW)
        self.bridge.tick()
        self.app.finished("OLD", 60, NOW - timedelta(hours=2) + timedelta(seconds=1))
        self.app.records.pop("SHORT")
        self.bridge.tick()
        self.assertEqual(FakeClient.opened, [])
        self.assertIsNone(self.store.session("OLD").get("close"))
        rows = {row["id"]: row["close"]["status"] for row in self.bridge.closings()}
        self.assertEqual(rows["OLD"], "pending")

    def test_closing_with_t3_closed_fails_and_says_how_to_fix_it(self):
        self.app.finished("S1", 60, NOW)
        FakeClient.fail = t3api.T3Error("T3 Code no está abierto.", unavailable=True)
        self.assertEqual(self.bridge.tick()["status"], "failed")
        close = self.store.session("S1")["close"]
        self.assertEqual((close["status"], close["unavailable"]), ("failed", True))
        # Ángel hears about it without the panel open, with the fix.
        self.assertEqual(len(self.notified), 1)
        self.assertIn("no estaba abierto", self.notified[0][1])
        FakeClient.fail = None
        self.assertEqual(self.bridge.launch_close("S1")["close"]["status"], "launched")
        self.assertNotIn("unavailable", self.store.session("S1")["close"])

    def test_failed_closing_is_notified_once(self):
        self.app.finished("S1", 60, NOW)
        FakeClient.fail = t3api.T3Error("T3 no responde")
        self.bridge.auto_close("S1")
        self.bridge.auto_close("S1")  # The panel's watcher and Deep Work's trigger both see the same failure.
        self.assertEqual(len(self.notified), 1)
        FakeClient.fail = None

    def test_closing_agent_failing_right_away_is_notified(self):
        self.app.finished("S1", 60, NOW)
        runs = iter([None, "failed"])
        self.bridge.sleep = lambda seconds: None
        with mock.patch.object(activity, "latest_run", side_effect=lambda *args: next(runs, "failed")):
            entry = self.bridge.auto_close("S1", watch=60)
        self.assertEqual(entry["close"]["status"], "launched")
        self.assertEqual(len(self.notified), 1)
        self.assertIn("falló", self.notified[0][1])

    def test_sessions_with_the_same_objective_and_minute_get_their_own_threads(self):
        self.app.finished("SESSION-A", 20, NOW)
        self.app.finished("SESSION-B", 20, NOW)
        first = self.bridge.launch_close("SESSION-A")["close"]
        second = self.bridge.launch_close("SESSION-B")["close"]
        self.assertNotEqual(first["threadId"], second["threadId"])
        self.assertNotEqual(first["threadTitle"], second["threadTitle"])
        self.assertEqual(len(FakeClient.created), 2)

    def test_split_within_rounding_is_saved_to_the_exact_focus_minutes(self):
        self.app.finished("S1", 60, NOW)
        entry = self.complete("S1", {"summary": "x", "projects": [{"project": "A", "minutes": 41}, {"project": "B", "minutes": 20}],
                                            "sessionEndedAt": iso(NOW)})
        self.assertEqual(entry["result"]["projects"], [{"project": "A", "minutes": 40}, {"project": "B", "minutes": 20}])

    def test_a_failed_automatic_opening_is_not_retried_by_the_other_trigger(self):
        self.app.finished("S1", 60, NOW)
        FakeClient.fail = t3api.T3Error("T3 no responde")
        self.bridge.auto_close("S1")
        FakeClient.fail = None
        self.now = NOW + timedelta(seconds=3)
        self.bridge.auto_close("S1")  # The panel's watcher, a moment later: Ángel retries by hand.
        self.assertEqual((len(self.notified), FakeClient.opened), (1, []))
        self.assertEqual(self.bridge.launch_close("S1")["close"]["status"], "launched")

    def test_closing_opened_from_the_panel_is_watched_too(self):
        self.app.finished("S1", 60, NOW)
        self.bridge.launch_close("S1")  # The panel (or a finish from T3) got there before Deep Work's trigger.
        self.bridge.sleep = lambda seconds: None
        with mock.patch.object(activity, "latest_run", return_value="failed"):
            self.assertEqual(self.bridge.auto_close("S1", watch=60)["close"]["status"], "launched")
            self.assertEqual(len(self.notified), 1)

        def superseded(*args):  # Resumed and reopened meanwhile: that turn is no longer current, so not reported.
            close = self.store.session("S1")["close"]
            self.store.set_close("S1", "launched", **dict({k: v for k, v in close.items() if k != "status"},
                                                           turnCommand="newer"))
            return None
        self.notified.clear()
        self.store.update(lambda state: state["sessions"]["S1"]["close"].pop("noticeFor"))
        runs = iter([lambda *args: None, superseded, lambda *args: "failed"])  # The claim's own check first.
        with mock.patch.object(activity, "latest_run", side_effect=lambda *args: next(runs)(*args)):
            self.bridge.auto_close("S1", watch=60)
        self.assertEqual(self.notified, [])
        self.assertEqual(len(FakeClient.opened), 1)

    def test_complete_saves_note_and_result(self):
        self.app.finished("S1", 60, NOW, note="Me costó arrancar")
        self.store.set_close("S1", "launched", threadId="th")
        result = {"summary": "Terminé el informe.", "projects": [{"project": "Universidad", "minutes": 60}], "plan": "cumplido",
                  "notion": [{"page": "p", "changes": ["Estado: Hecho"]}], "sessionEndedAt": iso(NOW)}
        entry = self.complete("S1", result)
        self.assertEqual(entry["close"]["status"], "done")
        self.assertEqual(entry["close"]["threadId"], "th")
        self.assertEqual(entry["result"]["plan"], "cumplido")
        self.assertEqual(self.app.records["S1"]["note"], "Me costó arrancar\n\n" + NOTE_MARK + "\nTerminé el informe.")
        for bad in ({}, dict(result, projects=[]), dict(result, plan="quizá"), dict(result, projects=[{"project": "X", "minutes": "5"}]),
                    dict(result, projects=[{"project": "Universidad", "minutes": 90}])):
            with self.assertRaises(BridgeError):
                self.complete("S1", bad)
        check = self.complete("S1", dict(result, summary="Otro."), check=True)
        self.assertEqual((check["ok"], check["noteLimit"]), (True, 16384))
        self.assertIn("Terminé el informe.", self.app.records["S1"]["note"])  # The check writes nothing.
        self.app.records["S1"]["note"] = "x" * 16380  # Deep Work's own limit is 16384 bytes.
        for checking in (True, False):
            with self.assertRaises(BridgeError) as caught:
                self.complete("S1", result, check=checking)
            self.assertEqual(caught.exception.code, "note_too_long")
        self.assertEqual(self.app.records["S1"]["note"], "x" * 16380)

    def test_a_moved_stretch_makes_the_proposal_stale(self):
        record = self.app.finished("S1", 60, NOW)
        info = report.close_info(self.app, self.store, "S1", Path(self.folder.name) / "none.sqlite", Path(self.folder.name))
        result = {"summary": "Informe.", "projects": [{"project": "U", "minutes": 60}], "sessionEndedAt": record["endedAt"],
                  "segmentsKey": info["session"]["segmentsKey"]}
        self.assertTrue(self.bridge.complete("S1", result, check=True)["ok"])
        # Same total and same end, but the first stretch moved in the calendar: the reviewed hours are not these.
        record["segments"] = [{"start": iso(NOW - timedelta(minutes=90)), "end": iso(NOW - timedelta(minutes=60))},
                              {"start": iso(NOW - timedelta(minutes=30)), "end": iso(NOW)}]
        for missing in (result, {k: v for k, v in result.items() if k != "segmentsKey"}):
            with self.assertRaises(BridgeError) as caught:
                self.bridge.complete("S1", missing, check=True)
            self.assertEqual(caught.exception.code, "stale_close")

    def test_a_stretch_moved_after_closing_reopens_it(self):
        record = self.app.finished("S1", 60, NOW)
        self.bridge.launch_close("S1")
        thread = self.store.session("S1")["close"]["threadId"]
        self.complete("S1", {"summary": "Informe.", "projects": [{"project": "U", "minutes": 60}], "sessionEndedAt": record["endedAt"]})
        row = lambda: next(item for item in self.bridge.closings() if item["id"] == "S1")
        self.assertEqual(row()["close"]["status"], "done")
        record["segments"] = [{"start": iso(NOW - timedelta(minutes=90)), "end": iso(NOW - timedelta(minutes=60))},
                              {"start": iso(NOW - timedelta(minutes=30)), "end": iso(NOW)}]
        self.bridge._recent = (0.0, None)
        self.assertEqual((row()["close"]["status"], row()["close"].get("extended")), ("pending", True))
        self.bridge.launch_close("S1")
        self.assertEqual(self.store.session("S1")["close"]["threadId"], thread)  # Updated in the same thread.
        self.assertIn("cambiaron de hora", FakeClient.opened[-1]["prompt"])  # Re-checked whole, not just extended.

    def test_pending_notion_changes_stay_visible(self):
        self.app.finished("S1", 60, NOW)
        self.store.set_close("S1", "launched", threadId="th", environmentId="env")
        entry = self.complete("S1", {"summary": "x", "projects": [{"project": "U", "minutes": 60}], "sessionEndedAt": iso(NOW),
                                     "notion": [{"page": "p", "changes": ["Estado: Hecho"], "pending": True}]})
        self.assertEqual(entry["close"]["notionPending"], 1)
        self.assertIsNone(self.bridge.launch_close("S1", automatic=True))  # Never on its own.
        # T3 down when reopening: the closing fails, the pending changes stay listed (also when old) and retryable.
        FakeClient.fail = t3api.T3Error("T3 Code no está abierto.", unavailable=True)
        with self.assertRaises(BridgeError):
            self.bridge.launch_close("S1")
        FakeClient.fail = None
        self.now = NOW + timedelta(days=20)
        self.bridge._recent = (0.0, None)
        with mock.patch.object(self.bridge, "_turn_failed", return_value=False):
            row = next(item for item in self.bridge.closings() if item["id"] == "S1")
        self.assertEqual((row["close"]["status"], row["close"]["notionPending"]), ("failed", 1))
        self.now = NOW
        self.bridge._recent = (0.0, None)
        # A stretch moved after that failure (same end): the retry re-checks the whole closing, not just Notion.
        record = self.app.records["S1"]
        record["segments"] = [{"start": iso(NOW - timedelta(minutes=90)), "end": iso(NOW - timedelta(minutes=60))},
                              {"start": iso(NOW - timedelta(minutes=30)), "end": iso(NOW)}]
        FakeClient.threads["th"] = {"title": "t", "createdAt": NOW, "messages": []}
        self.bridge.launch_close("S1")
        self.assertIn("cambiaron de hora", FakeClient.opened[-1]["prompt"])
        record["segments"] = [{"start": iso(NOW - timedelta(minutes=60)), "end": iso(NOW)}]
        self.store.set_close("S1", "done", **{k: v for k, v in entry["close"].items() if k != "status"})
        FakeClient.threads["th"] = {"title": "t", "createdAt": NOW, "messages": []}
        self.bridge.launch_close("S1")
        self.assertIn("Notion pendientes", FakeClient.opened[-1]["prompt"])
        self.store.set_close("S1", "done", **{k: v for k, v in entry["close"].items() if k != "status"})
        self.now = NOW + timedelta(days=20)  # Long out of the recent sessions: still listed until applied.
        self.bridge._recent = (0.0, None)
        with mock.patch.object(self.bridge, "_turn_failed", return_value=False):
            self.assertIn("S1", [item["id"] for item in self.bridge.closings()])
        self.now = NOW
        self.bridge._recent = (0.0, None)
        with mock.patch.object(self.bridge, "_turn_failed", return_value=False):
            row = next(item for item in self.bridge.closings() if item["id"] == "S1")
        self.assertEqual((row["close"]["status"], row["close"]["notionPending"]), ("done", 1))
        self.assertTrue(row["close"]["link"])

    def test_skip_never_loses_to_a_closing_being_opened(self):
        self.app.finished("S1", 60, NOW)
        self.store.set_close("S1", "launching", startedAt=iso(NOW), turnCommand="c1")
        with self.assertRaises(BridgeError) as caught:
            self.bridge.skip("S1")
        self.assertEqual(caught.exception.code, "already_closed")
        self.assertEqual(self.store.session("S1")["close"]["status"], "launching")
        self.store.set_close("S1", "failed", error="x")
        self.assertEqual(self.bridge.skip("S1")["close"]["status"], "skipped")

    def test_note_merge_replaces_previous_summary(self):
        self.bridge.store.save_launcher("/opt/deep-work-t3")
        self.assertEqual((self.store.home / "launcher").read_text(), "/opt/deep-work-t3\n")
        once = merge_note("Mía", "A")
        self.assertEqual(merge_note(once, "B"), "Mía\n\n" + NOTE_MARK + "\nB")
        self.assertEqual(merge_note("", "B"), NOTE_MARK + "\nB")


class PanelServer(Base):
    def setUp(self):
        super().setUp()
        self.http = ThreadingHTTPServer(("127.0.0.1", 0), server.make_handler(self.bridge, "tok", 0))
        port = self.http.server_port
        self.http.RequestHandlerClass = server.make_handler(self.bridge, "tok", port)
        threading.Thread(target=self.http.serve_forever, daemon=True).start()
        self.addCleanup(self.http.server_close)
        self.addCleanup(self.http.shutdown)
        self.base = "http://127.0.0.1:%d" % port

    def call(self, path, body=None, headers=None):
        request = urllib.request.Request(self.base + path, data=None if body is None else json.dumps(body).encode(),
                                         headers=dict({"Content-Type": "application/json"}, **(headers or {})))
        try:
            with urllib.request.urlopen(request, timeout=5) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as error:
            return error.code, error.read()

    def test_page_carries_token_and_api_needs_it(self):
        status, page = self.call("/")
        self.assertEqual(status, 200)
        self.assertIn(b'content="tok"', page)
        self.assertEqual(self.call("/api/state")[0], 401)
        self.assertEqual(self.call("/api/state", headers={"X-Deep-Work-Token": "tok", "Host": "evil.test"})[0], 403)
        self.assertEqual(self.call("/api/focus/start", {"minutes": 30}, {"X-Deep-Work-Token": "tok", "Origin": "http://evil.test"})[0], 403)
        status, body = self.call("/api/state", headers={"X-Deep-Work-Token": "tok"})
        self.assertEqual(status, 200)
        self.assertTrue(json.loads(body)["deepWork"]["available"])

    def test_start_and_errors_through_api(self):
        headers = {"X-Deep-Work-Token": "tok"}
        status, body = self.call("/api/focus/start", {"minutes": 45, "objective": "Leer", "project": "Personal"}, headers)
        self.assertEqual(status, 200, body)
        self.assertEqual(self.store.session("S-NEW")["project"], "Personal")
        status, body = self.call("/api/focus/start", {"minutes": 45}, headers)
        self.assertEqual((status, json.loads(body)["error"]), (409, "busy"))
        self.assertEqual(self.call("/api/nope", {}, headers)[0], 404)
        self.assertEqual(server.running(1), False)


class Report(Base):
    def test_week_hours_plan_and_markdown(self):
        monday = datetime(2026, 11, 16, 9, 0).astimezone()
        self.app.finished("A", 60, monday + timedelta(hours=1), "Informe")
        self.app.finished("B", 30, monday + timedelta(days=1, hours=1), "API")
        self.store.patch_session("A", result={"projects": [{"project": "uni", "minutes": 40}, {"project": "T3 Code · Deep Work", "minutes": 20}], "plan": "cumplido"})
        self.store.set_close("A", "done")
        self.store.patch_session("B", project="Tienda")
        logs = Path(self.folder.name) / "logs"
        logs.mkdir()
        (logs / "registro-2026-11-16.json").write_text(json.dumps({"schema": "deep-work.log/1", "tasks": [
            {"inToday": True, "estimateMinutes": 60, "realMinutes": 70, "outcome": "hecha"},
            {"inToday": True, "estimateMinutes": 30, "realMinutes": 0, "outcome": "sin tocar"},
            {"inToday": False, "estimateMinutes": 99}]}))
        original = report.projects
        report.projects = lambda config=None: [{"name": "Universidad", "aliases": ["Uni"], "combines": []}, {"name": "T3 Code", "aliases": [], "combines": []}]
        self.addCleanup(setattr, report, "projects", original)
        week = report.week(self.app, self.store, date(2026, 11, 18), logs)
        self.assertEqual(week["week"], "2026-11-16")
        self.assertEqual(week["totalMinutes"], 90)
        self.assertEqual({item["project"]: item["minutes"] for item in week["byProject"]}, {"Universidad": 40, "T3 Code": 20, "Tienda": 30})
        self.assertEqual(week["attributionSources"], {"cierre": 1, "inicio": 1})
        self.assertEqual(week["closes"], {"done": 1, "pending": 1, "skipped": 0})
        self.assertEqual((week["plan"]["tasks"], week["plan"]["done"], week["plan"]["untouched"], week["plan"]["estimateMinutes"]), (2, 1, 1, 90))
        text = report.markdown(week)
        self.assertIn("Universidad: 40 min", text)
        # Days are local: a session at 00:10 on Monday in Madrid (23:10 UTC on Sunday) belongs to Monday.
        local = datetime(2026, 11, 23, 0, 10).astimezone()
        self.app.finished("C", 30, local + timedelta(minutes=30))
        next_week = report.week(self.app, self.store, date(2026, 11, 23), logs)
        self.assertEqual([item["day"] for item in next_week["byDay"]][-1], "2026-11-23")
        self.assertIn("1 h 30 min", text)

    def test_session_across_midnight_counts_for_each_day_and_week(self):
        sunday = datetime(2026, 11, 22, 23, 30).astimezone()
        record = self.app.finished("X", 60, sunday + timedelta(hours=1))
        self.store.patch_session("X", project="Tienda")
        this_week = report.week(self.app, self.store, date(2026, 11, 18))
        next_week = report.week(self.app, self.store, date(2026, 11, 23))
        self.assertEqual((this_week["totalMinutes"], next_week["totalMinutes"]), (30, 30))
        self.assertEqual(next_week["byDay"], [{"day": "2026-11-23", "minutes": 30, "sessions": 1}])
        self.assertEqual(next_week["byProject"][0]["minutes"], 30)
        self.assertEqual(record["elapsedMs"], 3600000)

    def test_session_resumed_days_later_counts_in_the_later_week(self):
        saturday = datetime(2026, 11, 21, 10, 0).astimezone()
        monday = datetime(2026, 11, 23, 10, 0).astimezone()
        record = self.app.finished("R", 60, monday + timedelta(minutes=30))
        record.update(startedAt=iso(saturday), segments=[{"start": iso(saturday), "end": iso(saturday + timedelta(minutes=30))},
                                                         {"start": iso(monday), "end": iso(monday + timedelta(minutes=30))}])
        this_week = report.week(self.app, self.store, date(2026, 11, 18))
        next_week = report.week(self.app, self.store, date(2026, 11, 23))
        self.assertEqual((this_week["totalMinutes"], next_week["totalMinutes"]), (30, 30))
        self.assertEqual(next_week["byDay"], [{"day": "2026-11-23", "minutes": 30, "sessions": 1}])

    def test_open_session_proposal_is_stale(self):
        self.app.finished("S1", 60, NOW)
        ended = self.app.records["S1"]["endedAt"]
        # Resumed and still running: like Deep Work, it is the active session and not among the saved ones.
        self.app.active = dict(self.app.records.pop("S1"), endedAt=None, phase="running")
        with self.assertRaises(BridgeError) as caught:
            self.complete("S1", {"summary": "x", "projects": [{"project": "A", "minutes": 60}],
                                        "sessionEndedAt": ended}, check=True)
        self.assertEqual(caught.exception.code, "stale_close")

    def test_resumed_closing_keeps_each_week_with_its_own_split(self):
        sunday = datetime(2026, 11, 22, 18, 0).astimezone()
        monday = datetime(2026, 11, 23, 10, 0).astimezone()
        first_end = iso(sunday + timedelta(minutes=60))
        record = self.app.finished("W", 90, monday + timedelta(minutes=30))
        record.update(startedAt=iso(sunday), segments=[{"start": iso(sunday), "end": first_end},
                                                       {"start": iso(monday), "end": iso(monday + timedelta(minutes=30))}])
        self.store.patch_session("W", project="B", result={"projects": [{"project": "A", "minutes": 60}], "sessionEndedAt": first_end})
        before = report.week(self.app, self.store, date(2026, 11, 18))
        after = report.week(self.app, self.store, date(2026, 11, 23))
        self.assertEqual({item["project"]: item["minutes"] for item in before["byProject"]}, {"A": 60})
        self.assertEqual({item["project"]: item["minutes"] for item in after["byProject"]}, {"B": 30})
        self.assertEqual(after["attributionSources"], {"cierre parcial": 1})

    def test_a_pending_extension_does_not_carry_the_earlier_verdict(self):
        sunday, monday = datetime(2026, 11, 22, 19, 0, tzinfo=timezone.utc), datetime(2026, 11, 23, 9, 0, tzinfo=timezone.utc)
        record = self.app.finished("V", 30, sunday + timedelta(minutes=30))
        self.complete("V", {"summary": "A", "projects": [{"project": "A", "minutes": 30}], "plan": "cumplido",
                            "sessionEndedAt": record["endedAt"]})
        record["segments"].append({"start": iso(monday), "end": iso(monday + timedelta(minutes=30))})
        record.update(endedAt=iso(monday + timedelta(minutes=30)), elapsedMs=60 * 60000)
        before, after = (report.week(self.app, self.store, day) for day in (date(2026, 11, 22), date(2026, 11, 23)))
        self.assertEqual(before["sessionVerdicts"], {"cumplido": 1})
        self.assertEqual((after["sessionVerdicts"], after["closes"]["pending"]), ({}, 1))
        # Opening the extension's closing (or its failure) doesn't bring the earlier verdict back.
        for status in ("launching", "launched", "failed"):
            self.store.set_close("V", status, sessionEndedAt=record["endedAt"], threadId="th")
            self.assertEqual(report.week(self.app, self.store, date(2026, 11, 23))["sessionVerdicts"], {})

    def test_each_week_keeps_its_own_verdict_and_moved_stretches_count_where_they_are(self):
        sunday, monday = datetime(2026, 11, 22, 19, 0, tzinfo=timezone.utc), datetime(2026, 11, 23, 9, 0, tzinfo=timezone.utc)
        record = self.app.finished("V", 30, sunday + timedelta(minutes=30))
        self.complete("V", {"summary": "A", "projects": [{"project": "A", "minutes": 30}], "plan": "cumplido",
                            "sessionEndedAt": record["endedAt"]})
        record["segments"].append({"start": iso(monday), "end": iso(monday + timedelta(minutes=30))})
        record.update(endedAt=iso(monday + timedelta(minutes=30)), elapsedMs=60 * 60000, version="v2")
        self.complete("V", {"summary": "A y B", "projects": [{"project": "A", "minutes": 60}], "plan": "parcial",
                            "sessionEndedAt": record["endedAt"]})
        verdicts = [report.week(self.app, self.store, day)["sessionVerdicts"] for day in (date(2026, 11, 22), date(2026, 11, 23))]
        self.assertEqual(verdicts, [{"cumplido": 1}, {"parcial": 1}])
        # The Sunday stretch moved to Monday (same end): its minutes count on Monday, as the calendar now shows.
        record["segments"][0] = {"start": iso(monday - timedelta(hours=2)), "end": iso(monday - timedelta(hours=1, minutes=30))}
        before, after = (report.week(self.app, self.store, day) for day in (date(2026, 11, 22), date(2026, 11, 23)))
        self.assertEqual((before["totalMinutes"], after["totalMinutes"]), (0, 60))
        self.assertEqual({item["project"]: item["minutes"] for item in after["byProject"]}, {"A": 60})

    def test_reapproving_after_a_stretch_moved_splits_by_the_current_hours(self):
        sunday, monday = datetime(2026, 11, 22, 19, 0, tzinfo=timezone.utc), datetime(2026, 11, 23, 9, 0, tzinfo=timezone.utc)
        record = self.app.finished("M", 30, sunday + timedelta(minutes=30))
        self.complete("M", {"summary": "A", "projects": [{"project": "A", "minutes": 30}], "sessionEndedAt": record["endedAt"]})
        record["segments"].append({"start": iso(monday), "end": iso(monday + timedelta(minutes=30))})
        record.update(endedAt=iso(monday + timedelta(minutes=30)), elapsedMs=60 * 60000, version="v2")
        self.complete("M", {"summary": "A y B", "projects": [{"project": "A", "minutes": 30}, {"project": "B", "minutes": 30}],
                            "sessionEndedAt": record["endedAt"]})
        record["segments"][0] = {"start": iso(sunday + timedelta(hours=2)), "end": iso(sunday + timedelta(hours=2, minutes=30))}
        record["version"] = "v3"
        self.complete("M", {"summary": "A y B", "projects": [{"project": "A", "minutes": 30}, {"project": "B", "minutes": 30}],
                            "sessionEndedAt": record["endedAt"]})
        weeks = [report.week(self.app, self.store, day)["totalMinutes"] for day in (date(2026, 11, 22), date(2026, 11, 23))]
        self.assertEqual(weeks, [30, 30])

    def test_reapproving_a_resumed_closing_keeps_the_earlier_week(self):
        sunday = datetime(2026, 11, 22, 18, 0).astimezone()
        monday = datetime(2026, 11, 23, 10, 0).astimezone()
        first_end = iso(sunday + timedelta(minutes=60))
        record = self.app.finished("W", 60, sunday + timedelta(minutes=60))
        record["startedAt"] = iso(sunday)
        self.complete("W", {"summary": "A", "projects": [{"project": "A", "minutes": 60}], "sessionEndedAt": first_end})
        record.update(endedAt=iso(monday + timedelta(minutes=10)), elapsedMs=70 * 60000, version="v3",
                      segments=[{"start": iso(sunday), "end": first_end},
                                {"start": iso(monday), "end": iso(monday + timedelta(minutes=10))}])
        self.complete("W", {"summary": "A y B", "projects": [{"project": "A", "minutes": 60}, {"project": "B", "minutes": 10}],
                                   "sessionEndedAt": record["endedAt"]})
        before = report.week(self.app, self.store, date(2026, 11, 18))
        after = report.week(self.app, self.store, date(2026, 11, 23))
        self.assertEqual({item["project"]: item["minutes"] for item in before["byProject"]}, {"A": 60})
        self.assertEqual({item["project"]: item["minutes"] for item in after["byProject"]}, {"B": 10})
        self.assertEqual(after["attributionSources"], {"cierre": 1})
        # Saving the same closing again (a retry) keeps both weeks as they were.
        record["version"] = "v4"
        self.complete("W", {"summary": "A y B", "projects": [{"project": "A", "minutes": 60}, {"project": "B", "minutes": 10}],
                                   "sessionEndedAt": record["endedAt"]})
        self.assertEqual({item["project"]: item["minutes"] for item in report.week(self.app, self.store, date(2026, 11, 18))["byProject"]}, {"A": 60})
        self.assertEqual({item["project"]: item["minutes"] for item in report.week(self.app, self.store, date(2026, 11, 23))["byProject"]}, {"B": 10})
        # A correction that takes minutes away from A re-splits the whole session as approved.
        record["version"] = "v5"
        self.complete("W", {"summary": "Corregido", "projects": [{"project": "A", "minutes": 35}, {"project": "B", "minutes": 35}],
                                   "sessionEndedAt": record["endedAt"]})
        both = [report.week(self.app, self.store, date(2026, 11, day)) for day in (18, 23)]
        totals = {}
        for week in both:
            for item in week["byProject"]:
                totals[item["project"]] = totals.get(item["project"], 0) + item["minutes"]
        self.assertEqual(totals, {"A": 35, "B": 35})

    def test_an_extension_keeps_each_closings_minutes_in_its_own_week(self):
        sunday, monday = datetime(2026, 11, 22, 19, 0, tzinfo=timezone.utc), datetime(2026, 11, 23, 9, 0, tzinfo=timezone.utc)
        record = self.app.finished("W2", 10, sunday + timedelta(minutes=10))
        self.complete("W2", {"summary": "A", "projects": [{"project": "A", "minutes": 10}], "sessionEndedAt": record["endedAt"]})
        record["segments"].append({"start": iso(monday), "end": iso(monday + timedelta(minutes=11))})
        record.update(endedAt=iso(monday + timedelta(minutes=11)), elapsedMs=21 * 60000)
        self.complete("W2", {"summary": "A y B", "projects": [{"project": "A", "minutes": 10}, {"project": "B", "minutes": 11}],
                                    "sessionEndedAt": record["endedAt"]})
        split = [{item["project"]: item["minutes"] for item in report.week(self.app, self.store, day)["byProject"]}
                 for day in (date(2026, 11, 22), date(2026, 11, 23))]
        self.assertEqual(split, [{"A": 10}, {"B": 11}])

    def test_approving_a_split_never_moves_minutes_between_days(self):
        # 23:30 to 00:30 local: 30 minutes on each day, closed as A=31 and B=29.
        start = datetime.combine(date(2026, 11, 22), datetime.min.time().replace(hour=23, minute=30)).astimezone()
        record = self.app.finished("MID", 60, start + timedelta(minutes=60))
        record["segments"] = [{"start": iso(start), "end": iso(start + timedelta(minutes=60))}]
        cells = report.allocation(record, [{"until": record["endedAt"], "projects": [{"project": "A", "minutes": 31},
                                                                                    {"project": "B", "minutes": 29}]}])
        days, projects = {}, {}
        for (day, project), minutes in cells.items():
            days[day] = days.get(day, 0) + minutes
            projects[project] = projects.get(project, 0) + minutes
        self.assertEqual((sorted(days.values()), projects), ([30, 30], {"A": 31, "B": 29}))
        for rows, columns in (({1: 7, 2: 0, 3: 5}, {"x": 4, "y": 4, "z": 4}), ({1: 1, 2: 1, 3: 1}, {"x": 2, "y": 1})):
            filled = report._fill(rows, columns)
            self.assertEqual({row: sum(v for (r, _), v in filled.items() if r == row) for row in rows}, rows)
            self.assertEqual({c: sum(v for (_, k), v in filled.items() if k == c) for c in columns}, columns)

    def test_week_lists_every_session_of_a_busy_fortnight(self):
        class Busy:
            def __init__(self):
                start = datetime(2026, 11, 2, 8, 0, tzinfo=timezone.utc)
                self.all = [{"id": "S%03d" % index, "startedAt": iso(start + timedelta(hours=index))} for index in range(250)]

            def sessions(self, start, end):
                inside = [item for item in self.all if report.parse(start) <= report.parse(item["startedAt"]) < report.parse(end)]
                return {"ok": True, "sessions": inside[:report.LIST_LIMIT]}  # The oldest 200, as Deep Work answers.
        busy = Busy()
        listed = report.sessions_between(busy, datetime(2026, 11, 1, tzinfo=timezone.utc), datetime(2026, 11, 30, tzinfo=timezone.utc))
        self.assertEqual(sorted(item["id"] for item in listed["sessions"]), [item["id"] for item in busy.all])

    def test_finish_from_the_panel_answers_before_the_closing_opens(self):
        later = []
        self.bridge.background = later.append
        self.app.start(30, "Informe")
        answer = self.bridge.control("finish")
        self.assertIsNone(answer["focus"]["active"])
        self.assertEqual(answer["short"], report.session_minutes(answer["focus"]["lastFinished"]) < 10)
        self.assertEqual(FakeClient.opened, [])
        later[0]()
        self.assertEqual(len(FakeClient.opened), 1)

    def test_long_session_ended_today_is_listed_and_checked_against_its_minutes(self):
        record = self.app.finished("L", 60, NOW)
        record["startedAt"] = iso(NOW - timedelta(days=8))
        self.assertIn("L", [row["id"] for row in self.bridge.closings()])
        with self.assertRaises(BridgeError) as caught:
            self.complete("L", {"summary": "x", "projects": [{"project": "A", "minutes": 600}],
                                       "sessionEndedAt": record["endedAt"]}, check=True)
        self.assertEqual(caught.exception.code, "invalid_result")
        self.assertEqual(self.bridge.auto_close("L")["close"]["status"], "launched")

    def test_close_info_gathers_the_session_and_its_evidence(self):
        self.app.finished("S1", 60, NOW, objective="Informe")
        self.store.patch_session("S1", project="Universidad")
        info = report.close_info(self.app, self.store, "S1", Path(self.folder.name) / "none.sqlite", Path(self.folder.name))
        self.assertTrue(info["ok"])
        self.assertEqual((info["session"]["focusMinutes"], info["session"]["endedAt"], info["projectAtStart"]),
                         (60, self.app.records["S1"]["endedAt"], "Universidad"))
        self.assertEqual(len(info["session"]["segments"]), 1)
        self.assertFalse(info["activity"]["available"])
        self.assertEqual((info["suggestedProjects"], info["recentPullRequests"]), ([], []))

    def test_close_info_brings_the_plan_of_every_day_with_focus(self):
        record = self.app.finished("S1", 60, NOW)
        record["segments"].append({"start": iso(NOW + timedelta(days=1)), "end": iso(NOW + timedelta(days=1, minutes=20))})
        folder = Path(self.folder.name)
        next_day = (NOW + timedelta(days=1)).astimezone().date()
        (folder / ("registro-%s.json" % next_day.isoformat())).write_text(json.dumps({"schema": "deep-work.log/1", "tasks": ["x"]}))
        info = report.close_info(self.app, self.store, "S1", folder / "none.sqlite", folder)
        self.assertEqual([item["day"] for item in info["dayLogs"]][-1], next_day.isoformat())
        self.assertEqual(info["dayLogs"][-1]["log"]["tasks"], ["x"])

    def test_focus_ending_at_midnight_brings_only_its_own_day(self):
        start = datetime.combine(date(2026, 11, 22), datetime.min.time().replace(hour=23, minute=30)).astimezone()
        self.assertEqual(report.focus_days([{"start": iso(start), "end": iso(start + timedelta(minutes=30))}]), [date(2026, 11, 22)])
        self.assertEqual(report.focus_days([{"start": iso(start), "end": None}]), [])

    def test_watcher_checks_at_once_in_the_background(self):
        ticks, stop = [], threading.Event()
        bridge = mock.Mock(tick=lambda: (ticks.append(1), stop.set()))
        server.watch(bridge, stop, interval=60)
        self.assertEqual(ticks, [1])

    def test_an_old_split_a_minute_over_never_inflates_the_week(self):
        record = self.app.finished("OLD", 60, NOW)
        cells = report.allocation(record, [{"until": record["endedAt"], "projects": [{"project": "A", "minutes": 41},
                                                                                    {"project": "B", "minutes": 20}]}])
        self.assertEqual(sum(cells.values()), 60)

    def test_closings_opened_before_links_still_offer_the_thread(self):
        self.app.finished("S1", 60, NOW)
        self.store.set_close("S1", "launched", threadId="th", environmentId="env")
        self.assertEqual(self.bridge.closings()[0]["close"]["link"], "https://app.t3.codes/threads/env/th")

    def test_close_info_leaves_out_the_closing_threads(self):
        self.app.finished("S0", 30, NOW - timedelta(hours=1))
        self.store.set_close("S0", "launched", threadId="closing-0")
        self.app.finished("S1", 60, NOW)
        thread = lambda name, project: {"threadId": name, "title": name, "project": project, "runs": 3, "ownMessages": 0,
                                        "pullRequests": []}
        seen = {"available": True, "threads": [thread("closing-0", "Personal"), thread("work", "T3 Code")], "projects": []}
        with mock.patch.object(activity, "segments_window", return_value=seen), \
                mock.patch.object(activity, "open_pulls", return_value=[]):
            info = report.close_info(self.app, self.store, "S1", Path(self.folder.name) / "none.sqlite", Path(self.folder.name))
        self.assertEqual([item["threadId"] for item in info["activity"]["threads"]], ["work"])
        self.assertEqual(info["suggestedProjects"], [{"project": "T3 Code", "minutes": 60}])

    def test_slow_start_that_went_through_is_not_an_error(self):
        app = self.app
        original = app.start

        def slow(*args, **kwargs):
            original(*args, **kwargs)
            raise control.ControlTimeout("sin respuesta")

        app.start = slow
        answer = self.bridge.start(60, "Informe", project="Universidad")
        self.assertEqual((answer["warning"], answer["focus"]["active"]["id"]), ("slow_start", "S-NEW"))
        self.assertEqual(self.store.session("S-NEW")["project"], "Universidad")
        # A session open for another task is not this request's.
        with self.assertRaises(BridgeError):
            app.start = lambda *args, **kwargs: (_ for _ in ()).throw(control.ControlTimeout("sin respuesta"))
            self.bridge.start(60, "", task="otra")
        app.active = None
        app.start = lambda *args, **kwargs: (_ for _ in ()).throw(control.ControlTimeout("sin respuesta"))
        with self.assertRaises(BridgeError) as caught:
            self.bridge.start(60, "Informe")
        self.assertEqual(caught.exception.code, "timeout")

    def test_t3_projects_map_to_deep_work_projects(self):
        known = [{"name": "Tienda", "aliases": [], "combines": []}, {"name": "Bazar", "aliases": ["Estudio"], "combines": []},
                 {"name": "Universidad", "aliases": [], "combines": []}]
        self.assertEqual(report.resolve("Estudio · Vídeos", "/x/fotos-kit", known), "Bazar")
        self.assertEqual(report.resolve("Marketing", "/Users/a/Developer/Tienda/Marketing/marketing-api", known), "Tienda")
        self.assertEqual(report.resolve("Fotografía", "/Users/a/Desktop/Universidad/Curso/Fotografía", known), "Universidad")
        self.assertIsNone(report.resolve("No project", "/Users/a/.t3/scratch", known))
        self.app.finished("S1", 60, NOW)
        self.store.patch_session("S1", project="Tienda")
        thread = lambda name, project, root: {"threadId": name, "title": name, "project": project, "workspaceRoot": root,
                                              "runs": 3, "ownMessages": 0, "pullRequests": []}
        seen = {"available": True, "threads": [thread("a", "No project", "/Users/a/.t3/scratch"),
                                               thread("b", "Estudio · Vídeos", "/x/fotos-kit")], "projects": []}
        with mock.patch.object(report, "projects", return_value=known), \
                mock.patch.object(activity, "segments_window", return_value=seen), \
                mock.patch.object(activity, "open_pulls", return_value=[]):
            info = report.close_info(self.app, self.store, "S1", Path(self.folder.name) / "none.sqlite", Path(self.folder.name))
        self.assertEqual(sorted((item["project"], item["minutes"]) for item in info["suggestedProjects"]),
                         [("Bazar", 30), ("Tienda", 30)])
        self.assertEqual(info["unmappedProjects"], ["No project"])

    def test_skipping_keeps_the_closing_thread(self):
        self.app.finished("S1", 60, NOW)
        self.bridge.launch_close("S1")
        thread = self.store.session("S1")["close"]["threadId"]
        self.bridge.skip("S1")
        self.assertEqual(self.store.session("S1")["close"]["threadId"], thread)
        self.assertIn(thread, self.store.closing_threads())
        self.assertEqual(self.bridge.launch_close("S1")["close"]["threadId"], thread)

    def test_closing_rounding_never_leaves_minutes_out(self):
        session = {"elapsedMs": 61 * 60000, "tasks": []}
        split, source = report.attribution(session, {"result": {"projects": [{"project": "A", "minutes": 40},
                                                                             {"project": "B", "minutes": 20}]}}, [])
        self.assertEqual((sum(item["minutes"] for item in split), source), (61, "cierre"))

    def test_week_bounds_follow_local_midnights_across_a_clock_change(self):
        previous = os.environ.get("TZ")
        os.environ["TZ"] = "Europe/Madrid"
        time.tzset()
        try:
            _, start, end = report.week_bounds(date(2026, 10, 21))  # Clocks go back on Sunday 25 October.
            self.assertEqual((start.isoformat(), end.isoformat()), ("2026-10-19T00:00:00+02:00", "2026-10-26T00:00:00+01:00"))
        finally:
            if previous is None:
                os.environ.pop("TZ", None)
            else:
                os.environ["TZ"] = previous
            time.tzset()


class Activity(unittest.TestCase):
    def test_window_groups_children_and_splits_minutes(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "state.sqlite"
            db = sqlite3.connect(path)
            db.executescript("""
              CREATE TABLE orchestration_v2_projection_runs (thread_id, requested_at, completed_at);
              CREATE TABLE orchestration_v2_projection_messages (thread_id, role, created_at, payload_json);
              CREATE TABLE orchestration_v2_projection_threads (thread_id, title, project_id, payload_json, deleted_at);
              CREATE TABLE projection_projects (project_id, title, workspace_root);
              CREATE TABLE projection_thread_pull_requests (thread_id, url, repository, number, linked_at);
              INSERT INTO projection_projects VALUES ('p1', 'Deep Work', '/dw'), ('p2', 'Personal', '/p');
              INSERT INTO orchestration_v2_projection_threads VALUES
                ('t1', 'Integración', 'p1', '{"lineage":{},"pullRequests":[{"url":"https://github.com/x/y/pull/1","repository":"x/y","number":1,"linkedAt":"2026-11-20T17:19:00.000Z","snapshot":{"state":"merged","mergedAt":"2026-11-20T17:40:00Z"}}]}', NULL),
                ('c1', 'Revisión', 'p1', '{"lineage":{"parentThreadId":"t1","relationshipToParent":"subagent"},"pullRequests":[{"url":"https://github.com/x/y/pull/2","repository":"x/y","number":2,"linkedAt":"2026-11-20T17:14:00.000Z","snapshot":null}]}', NULL),
                ('t2', 'Correo', 'p2', '{}', NULL),
                ('t3', 'Fuera', 'p2', '{}', NULL);
              INSERT INTO orchestration_v2_projection_runs VALUES
                ('t1', '2026-11-20T17:10:00.000Z', '2026-11-20T17:20:00.000Z'),
                ('c1', '2026-11-20T17:12:00.000Z', '2026-11-20T17:15:00.000Z'),
                ('t2', '2026-11-20T17:30:00.000Z', '2026-11-20T17:33:00.000Z'),
                ('t3', '2026-11-20T15:00:00.000Z', '2026-11-20T15:10:00.000Z');
              INSERT INTO orchestration_v2_projection_messages VALUES
                ('t1', 'user', '2026-11-20T17:09:00.000Z', '{"createdBy":"user"}'),
                ('t1', 'user', '2026-11-20T17:11:00.000Z', '{"createdBy":"orchestrator"}');
              INSERT INTO projection_thread_pull_requests VALUES ('c1', 'https://github.com/x/y/pull/2', 'x/y', 2, '2026-11-20T17:14:00.000Z'),
                ('t4', 'https://github.com/x/z/pull/3', 'x/z', 3, '2026-11-20T17:40:00.000Z'),
                ('c5', 'https://github.com/x/z/pull/4', 'x/z', 4, '2026-11-20T17:41:00.000Z');
              INSERT INTO orchestration_v2_projection_threads VALUES ('t4', 'Antiguo', 'p1', '{}', NULL),
                ('t5', 'Padre quieto', 'p2', '{}', NULL),
                ('c5', 'Hijo', 'p1', '{"lineage":{"parentThreadId":"t5","relationshipToParent":"subagent"}}', NULL);
            """)
            db.commit()
            db.close()
            seen = activity.window("2026-11-20T18:00:00+01:00", "2026-11-20T19:00:00+01:00", path)
            self.assertTrue(seen["available"])
            # t4: only a PR linked. c5's PR goes to its idle parent t5, in the parent's project.
            self.assertEqual([item["threadId"] for item in seen["threads"]], ["t1", "t2", "t4", "t5"])
            idle = seen["threads"][-1]
            self.assertEqual((idle["project"], idle["children"], [pr["number"] for pr in idle["pullRequests"]]),
                             ("Personal", ["c5"], [4]))
            first = seen["threads"][0]
            self.assertEqual((first["runs"], first["ownMessages"], first["children"]), (2, 1, ["c1"]))
            self.assertEqual(sorted(item["number"] for item in first["pullRequests"]), [1, 2])  # The subagent's PR too.
            split = activity.split_minutes(60, seen["projects"])
            self.assertEqual(sum(item["minutes"] for item in split), 60)
            self.assertEqual(split[0], {"project": "Deep Work", "minutes": 50})
            self.assertFalse(activity.window("2026-11-20T18:00:00Z", "2026-11-20T19:00:00Z", Path(folder) / "none.sqlite")["available"])
            # A pause from 17:15 to 17:35 UTC leaves out the run of «Correo» and keeps the PR linked inside focus.
            split_seen = activity.segments_window([{"start": "2026-11-20T17:00:00Z", "end": "2026-11-20T17:15:00Z"},
                                                   {"start": "2026-11-20T17:35:00Z", "end": "2026-11-20T18:00:00Z"}], path)
            self.assertEqual(sorted(item["threadId"] for item in split_seen["threads"]), ["t1", "t4", "t5"])
            pulls = {item["threadId"]: [pr["number"] for pr in item["pullRequests"] if pr["linkedInside"]]
                     for item in split_seen["threads"]}
            self.assertEqual(pulls, {"t1": [2], "t4": [3], "t5": [4]})
            # PR 1 was linked during the pause: still listed (it may have changed during focus), marked as outside.
            earlier = [pr for pr in split_seen["threads"][0]["pullRequests"] if not pr["linkedInside"]]
            self.assertEqual([(pr["number"], pr["mergedInside"], pr["state"]) for pr in earlier], [(1, True, "merged")])
            # Every PR linked recently, idle threads included, for the skill to check what changed during focus.
            recent = activity.open_pulls("2026-11-01T00:00:00Z", path)
            self.assertEqual(sorted(item["number"] for item in recent), [1, 2, 3, 4])
            self.assertEqual(activity.open_pulls("2026-11-01T00:00:00Z", Path(folder) / "none.sqlite"), [])


if __name__ == "__main__":
    unittest.main()
