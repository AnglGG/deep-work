"""What happened in T3 during a time window, read from T3's local database (read-only, best effort).

The tables are T3's internal projection, not a public API: when they change or the file is missing, this returns
``available: false`` and the closing skill falls back to T3's own thread tools. Message text is never returned here;
the skill reads the threads it needs with those tools.
"""
from datetime import datetime, timezone
from pathlib import Path
import sqlite3

DEFAULT_DATABASE = Path.home() / ".t3/userdata/statev2.sqlite"

# T3 keeps each thread's PRs in its v2 payload (``pullRequests``, with GitHub's last snapshot); older builds also filled
# ``projection_thread_pull_requests``. Both are read when present, one row per thread and PR, times in T3's UTC form.
PULLS_V2 = """
SELECT t.thread_id AS thread_id, json_extract(p.value, '$.url') AS url, json_extract(p.value, '$.repository') AS repository,
       json_extract(p.value, '$.number') AS number, strftime('%Y-%m-%dT%H:%M:%fZ', json_extract(p.value, '$.linkedAt')) AS linked_at,
       strftime('%Y-%m-%dT%H:%M:%fZ', json_extract(p.value, '$.snapshot.mergedAt')) AS merged_at,
       json_extract(p.value, '$.snapshot.state') AS state
FROM orchestration_v2_projection_threads t, json_each(t.payload_json, '$.pullRequests') p
WHERE t.deleted_at IS NULL AND json_type(t.payload_json, '$.pullRequests') = 'array'
"""
PULLS_V1 = """
SELECT thread_id, url, repository, number, strftime('%Y-%m-%dT%H:%M:%fZ', linked_at) AS linked_at, NULL AS merged_at, NULL AS state
FROM projection_thread_pull_requests
"""


def _pulls(connection):
    """A subquery of every PR linked to a thread: thread_id, url, repository, number, linked_at, merged_at, state."""
    parts = [PULLS_V2]
    if connection.execute("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'projection_thread_pull_requests'").fetchone():
        parts.append(PULLS_V1)
    return ("(SELECT thread_id, url, MAX(repository) AS repository, MAX(number) AS number, MIN(linked_at) AS linked_at, "
            "MAX(merged_at) AS merged_at, MAX(state) AS state FROM (%s) GROUP BY thread_id, url)" % " UNION ALL ".join(parts))


QUERY = """
WITH window_runs AS (
  SELECT thread_id, COUNT(*) AS runs, MIN(requested_at) AS first_at, MAX(COALESCE(completed_at, requested_at)) AS last_at
  FROM orchestration_v2_projection_runs
  WHERE requested_at < :end AND COALESCE(completed_at, :now) > :start
  GROUP BY thread_id
), window_messages AS (
  SELECT thread_id, COUNT(*) AS own
  FROM orchestration_v2_projection_messages
  WHERE role = 'user' AND COALESCE(json_extract(payload_json, '$.createdBy'), 'user') = 'user'
    AND created_at >= :start AND created_at < :end
  GROUP BY thread_id
), window_pulls AS (
  SELECT DISTINCT thread_id FROM {pulls} AS pr
  WHERE (linked_at >= :start AND linked_at < :end) OR (merged_at >= :start AND merged_at < :end)
)
SELECT t.thread_id, t.title, t.project_id, COALESCE(p.title, ''), COALESCE(p.workspace_root, ''),
       json_extract(t.payload_json, '$.lineage.parentThreadId'),
       json_extract(t.payload_json, '$.lineage.relationshipToParent'),
       COALESCE(r.runs, 0), COALESCE(m.own, 0), r.first_at, r.last_at
FROM orchestration_v2_projection_threads t
LEFT JOIN window_runs r ON r.thread_id = t.thread_id
LEFT JOIN window_messages m ON m.thread_id = t.thread_id
LEFT JOIN window_pulls w ON w.thread_id = t.thread_id
LEFT JOIN projection_projects p ON p.project_id = t.project_id
WHERE (r.thread_id IS NOT NULL OR m.thread_id IS NOT NULL OR w.thread_id IS NOT NULL) AND t.deleted_at IS NULL
"""

THREADS = """
SELECT t.thread_id, t.title, t.project_id, COALESCE(p.title, ''), COALESCE(p.workspace_root, ''),
       json_extract(t.payload_json, '$.lineage.parentThreadId'),
       json_extract(t.payload_json, '$.lineage.relationshipToParent')
FROM orchestration_v2_projection_threads t
LEFT JOIN projection_projects p ON p.project_id = t.project_id
WHERE t.thread_id IN (%s)
"""

PULLS = """
SELECT thread_id, url, repository, number, linked_at, merged_at, state FROM {pulls} AS pr WHERE thread_id IN ({marks})
"""


def utc(stamp):
    """ISO 8601 with offset → T3's stored form (UTC, milliseconds, Z), so text order is time order."""
    value = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    if value.tzinfo is None:
        value = value.astimezone()
    return value.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def window(start, end, database=DEFAULT_DATABASE):
    """Threads with runs or Ángel's own messages in [start, end), grouped by project, root threads first."""
    try:
        connection = sqlite3.connect("file:%s?mode=ro" % Path(database), uri=True, timeout=2)
    except sqlite3.Error as error:
        return {"available": False, "reason": str(error)}
    try:
        connection.execute("PRAGMA query_only = ON")
        now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
        rows = connection.execute(QUERY.replace("{pulls}", _pulls(connection)), {"start": utc(start), "end": utc(end), "now": now}).fetchall()
        threads = {}
        for (thread_id, title, project_id, project, root, parent, relation, runs, own, first_at, last_at) in rows:
            threads[thread_id] = {
                "threadId": thread_id, "title": title, "projectId": project_id, "project": project,
                "workspaceRoot": root, "parentThreadId": parent, "relationship": relation,
                "runs": runs, "ownMessages": own, "firstAt": first_at, "lastAt": last_at, "pullRequests": [],
            }
        # A subagent's work counts for the thread that launched it, even if that thread was idle in the window.
        for _ in range(4):
            missing = sorted({item["parentThreadId"] for item in threads.values() if item["relationship"] == "subagent"
                              and item["parentThreadId"] and item["parentThreadId"] not in threads})
            if not missing:
                break
            for (thread_id, title, project_id, project, root, parent, relation) in connection.execute(
                    THREADS % ",".join("?" * len(missing)), missing):
                threads[thread_id] = {
                    "threadId": thread_id, "title": title, "projectId": project_id, "project": project,
                    "workspaceRoot": root, "parentThreadId": parent, "relationship": relation,
                    "runs": 0, "ownMessages": 0, "firstAt": None, "lastAt": None, "pullRequests": [],
                }
        if threads:
            marks = ",".join("?" * len(threads))
            for thread_id, url, repository, number, linked_at, merged_at, state in connection.execute(
                    PULLS.replace("{marks}", marks).replace("{pulls}", _pulls(connection)), list(threads)):
                threads[thread_id]["pullRequests"].append({"url": url, "repository": repository, "number": number,
                                                           "linkedAt": linked_at, "mergedAt": merged_at, "state": state})
    except sqlite3.Error as error:
        return {"available": False, "reason": str(error)}
    finally:
        connection.close()
    # Delegated children count for the thread that launched them (same project, same work).
    def root_of(item):
        seen = set()
        while item["relationship"] == "subagent" and item["parentThreadId"] in threads and item["threadId"] not in seen:
            seen.add(item["threadId"])
            item = threads[item["parentThreadId"]]
        return item

    roots = [item for item in threads.values() if root_of(item) is item]
    for child in threads.values():
        parent = root_of(child)
        if parent is not child:
            parent.setdefault("children", []).append(child["threadId"])
            parent["runs"] += child["runs"]
            parent["pullRequests"] += [item for item in child["pullRequests"] if item not in parent["pullRequests"]]
    projects = {}
    for item in roots:
        entry = projects.setdefault(item["project"] or "Sin proyecto", {"project": item["project"] or "Sin proyecto",
                                                                      "threads": 0, "runs": 0, "ownMessages": 0})
        entry["threads"] += 1
        entry["runs"] += item["runs"]
        entry["ownMessages"] += item["ownMessages"]
    roots.sort(key=lambda item: (-(item["ownMessages"] * 3 + item["runs"]), item["title"]))
    return {"available": True, "start": start, "end": end, "threads": roots,
            "projects": sorted(projects.values(), key=lambda entry: -(entry["ownMessages"] * 3 + entry["runs"]))}


def segments_window(segments, database=DEFAULT_DATABASE, now=None):
    """``window`` over each stretch of focus (pauses excluded), merged per thread.

    Each PR says whether it was linked inside the focus (``linkedInside``); one linked earlier counts only if it
    changed during the focus (merged, approved…), which the closing skill checks with T3's PR tools.
    """
    merged = None
    for segment in segments:
        end = segment.get("end") or now or datetime.now(timezone.utc).isoformat()
        part = window(segment["start"], end, database)
        if not part.get("available"):
            return part
        start_utc, end_utc = utc(segment["start"]), utc(end)
        for thread in part["threads"]:
            for item in thread["pullRequests"]:
                item["linkedInside"] = bool(item.get("linkedAt")) and start_utc <= item["linkedAt"] < end_utc
                item["mergedInside"] = bool(item.get("mergedAt")) and start_utc <= item["mergedAt"] < end_utc
        if merged is None:
            merged = part
            continue
        threads = {item["threadId"]: item for item in merged["threads"]}
        for thread in part["threads"]:
            known = threads.get(thread["threadId"])
            if known is None:
                merged["threads"].append(thread)
                threads[thread["threadId"]] = thread
                continue
            known["runs"] += thread["runs"]
            known["ownMessages"] += thread["ownMessages"]
            known["firstAt"] = min(filter(None, [known["firstAt"], thread["firstAt"]]), default=None)
            known["lastAt"] = max(filter(None, [known["lastAt"], thread["lastAt"]]), default=None)
            urls = {item["url"]: item for item in known["pullRequests"]}
            for item in thread["pullRequests"]:
                if item["url"] in urls:
                    for flag in ("linkedInside", "mergedInside"):
                        urls[item["url"]][flag] = urls[item["url"]][flag] or item[flag]
                else:
                    known["pullRequests"].append(item)
            known["children"] = sorted(set(known.get("children", []) + thread.get("children", [])))
        projects = {}
        for item in merged["threads"]:
            entry = projects.setdefault(item["project"] or "Sin proyecto", {"project": item["project"] or "Sin proyecto",
                                                                          "threads": 0, "runs": 0, "ownMessages": 0})
            entry["threads"] += 1
            entry["runs"] += item["runs"]
            entry["ownMessages"] += item["ownMessages"]
        merged["projects"] = sorted(projects.values(), key=lambda entry: -(entry["ownMessages"] * 3 + entry["runs"]))
    if merged is None:
        return {"available": True, "threads": [], "projects": []}
    merged["threads"].sort(key=lambda item: (-(item["ownMessages"] * 3 + item["runs"]), item["title"]))
    merged["segments"] = segments
    merged.pop("start", None)
    merged.pop("end", None)
    return merged


def open_pulls(since, database=DEFAULT_DATABASE, limit=40):
    """PRs linked to any T3 thread since ``since`` (most recent first, at most ``limit``), with the thread and project.

    One of them may have changed during the focus (merged, approved) from a thread that was otherwise idle: the closing
    skill checks their timeline with the PR tools. Empty when the database can't be read.
    """
    try:
        connection = sqlite3.connect("file:%s?mode=ro" % Path(database), uri=True, timeout=2)
    except sqlite3.Error:
        return []
    try:
        connection.execute("PRAGMA query_only = ON")
        rows = connection.execute(
            "SELECT pr.url, pr.repository, pr.number, pr.thread_id, t.title, COALESCE(p.title, ''), pr.merged_at, pr.state "
            "FROM " + _pulls(connection) + " AS pr "
            "JOIN orchestration_v2_projection_threads t ON t.thread_id = pr.thread_id AND t.deleted_at IS NULL "
            "LEFT JOIN projection_projects p ON p.project_id = t.project_id "
            "WHERE pr.linked_at >= ? OR pr.merged_at >= ? ORDER BY MAX(pr.linked_at, COALESCE(pr.merged_at, '')) DESC LIMIT ?",
            (utc(since), utc(since), limit)).fetchall()
    except sqlite3.Error:
        return []
    finally:
        connection.close()
    return [{"url": url, "repository": repository, "number": number, "threadId": thread, "title": title, "project": project,
             "mergedAt": merged_at, "state": state}
            for url, repository, number, thread, title, project, merged_at, state in rows]


def latest_run(thread_id, since, database=DEFAULT_DATABASE):
    """Status of the thread's latest run requested at or after ``since`` (None if none yet or unreadable)."""
    try:
        connection = sqlite3.connect("file:%s?mode=ro" % Path(database), uri=True, timeout=2)
    except sqlite3.Error:
        return None
    try:
        connection.execute("PRAGMA query_only = ON")
        row = connection.execute(
            "SELECT status FROM orchestration_v2_projection_runs WHERE thread_id = ? AND requested_at >= ? "
            "ORDER BY ordinal DESC LIMIT 1", (thread_id, utc(since))).fetchone()
        return row[0] if row else None
    except sqlite3.Error:
        return None
    finally:
        connection.close()


def accepted(command_ids, database=DEFAULT_DATABASE):
    """Which of these commands T3 already accepted (its receipts), or None when the database can't be read."""
    ids = [item for item in command_ids if item]
    if not ids:
        return set()
    try:
        connection = sqlite3.connect("file:%s?mode=ro" % Path(database), uri=True, timeout=2)
    except sqlite3.Error:
        return None
    try:
        connection.execute("PRAGMA query_only = ON")
        marks = ",".join("?" * len(ids))
        found = set()
        for table in ("orchestration_v2_command_receipts", "orchestration_command_receipts"):
            found.update(row[0] for row in connection.execute(
                "SELECT command_id FROM %s WHERE command_id IN (%s) AND status = 'accepted'" % (table, marks), ids))
        return found
    except sqlite3.Error:
        return None
    finally:
        connection.close()


def split_minutes(minutes, projects):
    """An estimate of focus minutes per project, by share of activity (own messages weigh 3, runs 1).

    Rounded to whole minutes that add up to ``minutes``; empty without activity.
    """
    weights = [(entry["project"], entry["ownMessages"] * 3 + entry["runs"]) for entry in projects]
    total = sum(weight for _, weight in weights)
    if total <= 0 or minutes <= 0:
        return []
    raw = [(name, minutes * weight / total) for name, weight in weights]
    result = [[name, int(share)] for name, share in raw]
    left = minutes - sum(value for _, value in result)
    order = sorted(range(len(raw)), key=lambda index: -(raw[index][1] - int(raw[index][1])))
    for index in order[:left]:
        result[index][1] += 1
    return [{"project": name, "minutes": value} for name, value in result if value > 0]
