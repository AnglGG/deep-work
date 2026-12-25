"""Per-session closing data and the weekly tracking report.

Sources: Deep Work's sessions (focus time without pauses), the bridge's state (project chosen at start, closing
result) and the organizer's day logs (`registro-AAAA-MM-DD.json`, `deep-work.log/1`: planned tasks, estimate,
real minutes, outcome). Every figure says where it came from; nothing is invented when a source is missing.
"""
from datetime import date, datetime, time as dtime, timedelta
import hashlib
import json
from pathlib import Path

from . import activity

ORGANIZER_CONFIG = Path.home() / ".config/deep-work/organizer.json"
LOG_FOLDER = Path.home() / "Library/Application Support/Deep Work/Organizer/registro"
UNASSIGNED = "Sin asignar"
LOOKBACK_DAYS = 14
LIST_LIMIT = 200  # Deep Work's most sessions per answer (HandleFocusRequest.listSessions).


def local_iso(value):
    return value.astimezone().isoformat(timespec="seconds")


def parse(stamp):
    value = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    return value if value.tzinfo else value.astimezone()


def projects(config=ORGANIZER_CONFIG):
    """Deep Work's project list (names and aliases) from organizer.json; empty when unreadable."""
    try:
        with open(config, encoding="utf-8") as stream:
            listed = json.load(stream).get("projects", {}).get("list", [])
    except (OSError, ValueError, AttributeError):
        return []
    return [{"name": item["name"], "aliases": item.get("aliases", []), "combines": item.get("combines", [])}
            for item in listed if isinstance(item, dict) and item.get("name")]


def canonical(name, known):
    """A T3 project title or task project → Deep Work's project name (case-insensitive, aliases, «X · Y» → X)."""
    if not name:
        return UNASSIGNED
    candidates = [name, name.split(" · ")[0]]
    for candidate in candidates:
        lowered = candidate.strip().lower()
        for project in known:
            if lowered == project["name"].lower() or lowered in (alias.lower() for alias in project["aliases"]):
                return project["name"]
    return name.strip()


def resolve(name, root, known):
    """A T3 project → Deep Work's project: by title (``canonical``), else by a folder of its path named like a
    project or alias (deepest first: «…/Tienda/Marketing/api» → Tienda). None when nothing matches."""
    names = {project["name"] for project in known}
    hit = canonical(name, known) if name else None
    if hit in names:
        return hit
    for part in reversed(Path(root or "").parts):
        lowered = part.lower()
        for project in known:
            if lowered == project["name"].lower() or lowered in (alias.lower() for alias in project["aliases"]):
                return project["name"]
    return None


def session_minutes(session):
    return round(session.get("elapsedMs", 0) / 60000)


def segments_key(segments):
    """A short fingerprint of the focus stretches a closing reviewed: moving one in Deep Work's calendar changes it,
    even when the total and the end stay the same."""
    def stamp(value):
        return str(int(parse(value).timestamp())) if value else "-"
    text = ";".join("%s/%s" % (stamp(item.get("start")), stamp(item.get("end"))) for item in segments or [])
    return hashlib.sha1(text.encode("utf-8")).hexdigest()[:16]


def outdated(session, entry):
    """The session changed after its closing: resumed (an earlier end) or its stretches moved, so it needs updating."""
    close = entry.get("close") or {}
    ended = close.get("sessionEndedAt")
    if (close.get("status") in ("launched", "done") and bool(ended) and bool(session.get("endedAt"))
            and parse(session["endedAt"]) != parse(ended)):
        return True
    # Or a stretch moved in Deep Work's calendar after the closing was approved (same end, other hours).
    return (close.get("status") == "done" and bool(close.get("segmentsKey")) and bool(session.get("segments"))
            and segments_key(session["segments"]) != close["segmentsKey"])


def fallback(session, entry, known):
    """Where minutes without a closing go: the project chosen at start, else its task's."""
    if entry.get("project"):
        return canonical(entry["project"], known), "inicio"
    tasks = session.get("tasks") or []
    if tasks and tasks[0].get("project"):
        return canonical(tasks[0]["project"], known), "tarea"
    return UNASSIGNED, "sin datos"


def attribution(session, entry, known):
    """Minutes per project for one session: the closing result, else the project chosen at start, else its task's.

    If the session was resumed after its closing, the minutes the closing doesn't cover go to the fallback project
    («cierre parcial»), so the per-project total always matches the focus minutes.
    """
    result = entry.get("result") or {}
    minutes = session_minutes(session)
    if result.get("projects"):
        split = [{"project": canonical(item["project"], known), "minutes": int(item["minutes"])} for item in result["projects"]]
        extra = minutes - sum(item["minutes"] for item in split)
        if abs(extra) <= 1:  # The closing may round a minute off: the largest project absorbs it.
            if extra:
                max(split, key=lambda item: item["minutes"])["minutes"] += extra
            return [item for item in split if item["minutes"] > 0], "cierre"
        project, _ = fallback(session, entry, known)
        known_item = next((item for item in split if item["project"] == project), None)
        if known_item:
            known_item["minutes"] += extra
        else:
            split.append({"project": project, "minutes": extra})
        return split, "cierre parcial"
    project, source = fallback(session, entry, known)
    return [{"project": project, "minutes": minutes}], source


def close_info(deep_work, store, session_id, database=activity.DEFAULT_DATABASE, logs=LOG_FOLDER):
    """Everything the closing skill needs for one session, in one JSON."""
    read = deep_work.read(session_id)
    if not read.get("ok"):
        return {"ok": False, "error": read.get("error", "unavailable")}
    record = read["record"]
    start = parse(record["startedAt"])
    end = parse(record["endedAt"]) if record.get("endedAt") else datetime.now().astimezone()
    listed = deep_work.sessions(local_iso(start - timedelta(seconds=1)), local_iso(start + timedelta(seconds=1)))
    session = next((item for item in listed.get("sessions") or [] if item["id"] == session_id), {})
    entry = store.session(session_id)
    known = projects()
    # Only the stretches of focus count: what happened during pauses or after the end is not this session's work.
    segments = session.get("segments") or [{"start": record["startedAt"], "end": record.get("endedAt")}]
    seen = activity.segments_window(segments, database)
    if seen.get("available"):
        # The closing threads this bridge opened (an earlier one may still be running) are not the session's work.
        closings = store.closing_threads()
        seen["threads"] = [item for item in seen["threads"] if item["threadId"] not in closings]
        seen["projects"] = activity.by_project(seen["threads"])
    minutes = session_minutes(session) if session else round((end - start).total_seconds() / 60)
    suggestion, unmapped = [], []
    if seen.get("available"):
        # Each thread under a Deep Work project; one that matches none (T3's «No project», a folder outside the
        # catalogue) goes to the session's own project, and is listed so the closing can place it.
        default, _ = fallback(session, entry, known)
        for thread in seen["threads"]:
            mapped = resolve(thread.get("project"), thread.get("workspaceRoot"), known) if known else None
            if mapped is None and thread.get("project") and thread["project"] not in unmapped:
                unmapped.append(thread["project"])
            thread["deepWorkProject"] = mapped or (default if known else canonical(thread.get("project"), known))
        suggestion = activity.split_minutes(minutes, activity.by_project(
            [dict(thread, project=thread["deepWorkProject"]) for thread in seen["threads"]]))
    return {
        "ok": True,
        "session": {"id": session_id, "objective": record["objective"], "kind": record["kind"],
                    "startedAt": record["startedAt"], "endedAt": record.get("endedAt"), "focusMinutes": minutes,
                    "note": record.get("note", ""), "tasks": session.get("tasks", []), "segments": segments,
                    "segmentsKey": segments_key(segments),
                    "calendarConflicts": record.get("calendarConflicts", 0)},
        "projectAtStart": entry.get("project"),
        "close": entry.get("close"),
        "previousResult": entry.get("result"),
        "activity": seen,
        # PRs linked in the last month, to check whether one changed during the focus from an idle thread.
        "recentPullRequests": [item for item in activity.open_pulls((start - timedelta(days=30)).isoformat(), database)
                               if not any(item["url"] == pr["url"] for thread in seen.get("threads", [])
                                          for pr in thread.get("pullRequests", []))],
        "suggestedProjects": suggestion,
        "unmappedProjects": unmapped,
        "dayLog": day_log(start.astimezone().date(), logs),
        # The organizer's plan of every day with focus (a session resumed the next day has two).
        "dayLogs": [{"day": day.isoformat(), "log": day_log(day, logs)} for day in focus_days(segments)],
        "knownProjects": [project["name"] for project in known],
    }


def focus_days(segments):
    """The local days with focus time, in order (a stretch ending exactly at midnight adds no day)."""
    if not any(segment.get("start") and segment.get("end") for segment in segments):
        return []
    pieces = _pieces({"segments": segments, "startedAt": segments[0].get("start")})
    return sorted({day for (day, _), seconds in pieces.items() if seconds > 0})


def day_log(day, folder=LOG_FOLDER):
    try:
        with open(Path(folder) / ("registro-%s.json" % day.isoformat()), encoding="utf-8") as stream:
            value = json.load(stream)
        return value if value.get("schema") == "deep-work.log/1" else None
    except (OSError, ValueError, AttributeError):
        return None


def share(total, weights):
    """``total`` split by ``weights`` into whole numbers that add up to it (largest remainder)."""
    weight = sum(weights)
    if weight <= 0 or total <= 0:
        return [0] * len(weights)
    raw = [total * item / weight for item in weights]
    result = [int(item) for item in raw]
    for index in sorted(range(len(raw)), key=lambda index: -(raw[index] - result[index]))[:total - sum(result)]:
        result[index] += 1
    return result


def _pieces(session, cuts=()):
    """Focus seconds per (local day, period): stretches split at local midnights and at ``cuts`` (ascending ends
    reviewed by approved closings). The period is the index of the first cut at or after the piece, or None for
    focus after the last cut (the session was resumed since); without cuts, 0."""
    cuts = list(cuts)
    pieces = {}
    for segment in session.get("segments") or [{"start": session["startedAt"], "end": session.get("endedAt")}]:
        if not segment.get("end"):
            continue
        start, end = parse(segment["start"]).astimezone(), parse(segment["end"]).astimezone()
        while start < end:
            stop = min([end, datetime.combine(start.date() + timedelta(days=1), dtime()).astimezone()]
                       + [cut for cut in cuts if start < cut])
            period = next((index for index, cut in enumerate(cuts) if stop <= cut), None) if cuts else 0
            key = (start.date(), period)
            pieces[key] = pieces.get(key, 0) + (stop - start).total_seconds()
            start = stop
    return pieces


def _fill(rows, columns):
    """Whole minutes per (row, column) with exactly these row and column totals (both add up to the same), close to
    proportional: floors first, then the largest remainders where both still lack minutes."""
    total = sum(rows.values())
    if not total:
        return {}
    raw = {(row, column): rows[row] * columns[column] / total for row in rows for column in columns}
    cells = {key: int(value) for key, value in raw.items()}
    need_row = {row: rows[row] - sum(cells[(row, column)] for column in columns) for row in rows}
    need_column = {column: columns[column] - sum(cells[(row, column)] for row in rows) for column in columns}
    def give(row, column):
        cells[(row, column)] += 1
        need_row[row] -= 1
        need_column[column] -= 1
    for row, column in sorted(raw, key=lambda key: -(raw[key] - cells[key])):
        if need_row[row] > 0 and need_column[column] > 0:
            give(row, column)
    # Both totals add up to the same, so while a row lacks minutes some column does too.
    for row in rows:
        for column in columns:
            while need_row[row] > 0 and need_column[column] > 0:
                give(row, column)
    return {key: value for key, value in cells.items() if value}


def allocation(session, approved=(), fallback_project=None, known=None):
    """The session's focus minutes per (local day, project), whole numbers that keep every total exact.

    Each approved closing's split (``approved``: its periods, oldest first) goes over the days of the focus it
    reviewed, project by project, so a project's approved minutes never change whatever week is asked; the focus no
    closing reviewed goes to ``fallback_project``. The minutes always add up to the session's focus minutes."""
    approved = list(approved)
    cuts = [parse(item["until"]).astimezone() for item in approved if item.get("until")]
    if approved and len(cuts) != len(approved):
        cuts = []  # An old closing without its reviewed end covers the whole session.
    pieces = _pieces(session, cuts)
    if not pieces:
        pieces = {(parse(session["startedAt"]).astimezone().date(), 0): 1.0}
    total = session_minutes(session)
    groups = {}
    for index, item in enumerate(approved):
        split = groups.setdefault(index if cuts else 0, {})
        for entry in item["projects"]:
            name = canonical(entry["project"], known) if known is not None else entry["project"]
            split[name] = split.get(name, 0) + int(entry["minutes"])
    rest = total - sum(sum(split.values()) for split in groups.values())
    for period in sorted(groups, key=lambda key: -1 if key is None else key, reverse=True):
        # An older closing approved a minute more than Deep Work counts (the rounding it allowed): the latest split
        # gives it back, from its largest project, so the week never shows more focus than there was.
        while rest < 0 and any(groups[period].values()):
            largest = max(groups[period], key=lambda name: groups[period][name])
            groups[period][largest] -= 1
            rest += 1
    if rest > 0:
        split = groups.setdefault(None if cuts else 0, {})
        split[fallback_project] = split.get(fallback_project, 0) + rest
    result = {}
    for period, split in groups.items():
        days = sorted(day for day, piece in pieces if piece == period) or [min(day for day, _ in pieces)]
        # Each day's minutes first (by its focus), then the projects inside them: approving a split moves minutes
        # between projects, never between days or weeks.
        quotas = share(sum(split.values()), [pieces.get((day, period), 1.0) for day in days])
        for (day, project), minutes in _fill(dict(zip(days, quotas)), split).items():
            result[(day, project)] = result.get((day, project), 0) + minutes
    return result


def minutes_by_day(session):
    """The session's focus minutes per local day."""
    days = {}
    for (day, _), minutes in allocation(session).items():
        days[day] = days.get(day, 0) + minutes
    return days


def periods(result):
    """The approved splits of a session, each for the focus up to the end it reviewed (oldest first)."""
    if not result.get("projects"):
        return []
    if result.get("periods"):
        return result["periods"]
    if result.get("sessionEndedAt"):
        return [{"until": result["sessionEndedAt"], "projects": result["projects"]}]
    return [{"until": None, "projects": result["projects"]}]


def stretches_moved(session, result):
    """The stretches its approved closing reviewed (up to the end it covered) are no longer the same: one moved in
    Deep Work's calendar. Stretches added by resuming the session afterwards don't count."""
    if not result.get("segmentsKey") or not session.get("segments"):
        return False
    end = parse(result["sessionEndedAt"]) if result.get("sessionEndedAt") else None
    reviewed = [item for item in session["segments"]
                if end is None or (item.get("end") and parse(item["end"]) <= end)]
    return segments_key(reviewed) != result["segmentsKey"]


def week_verdict(session, result, days):
    """The plan verdict of the latest approved closing that reviewed focus in these days; None when the only focus
    here is still to close (a resumed session whose update isn't approved yet)."""
    plan, approved = result.get("plan"), periods(result)
    cuts = [parse(item["until"]).astimezone() for item in approved if item.get("until")]
    if not plan or not approved or len(cuts) != len(approved) or stretches_moved(session, result):
        return plan
    present = {period for day, period in _pieces(session, cuts) if day in days and period is not None}
    return approved[max(present)].get("plan", plan) if present else None


def week_split(session, entry, known, days):
    """This week's minutes of one session: per day and per project, with where the split came from.

    Each approved closing splits the focus it reviewed; a later closing (the session was resumed) splits only the
    stretches it added, so approving it never changes earlier weeks. Focus after the last closing goes to the project
    chosen at start or its task's, as «cierre parcial».
    """
    result = entry.get("result") or {}
    approved = periods(result)
    project, source = fallback(session, entry, known)
    moved = bool(approved) and stretches_moved(session, result)
    if moved:
        # Its stretches moved after the closing: the approved split still holds, but over the current hours (one
        # period), never the old cuts, until the closing is updated.
        approved = [{"until": None, "projects": [item for period in approved for item in period["projects"]]}]
    per_day, split = {}, {}
    for (day, name), minutes in allocation(session, approved, project, known).items():
        if day in days:
            per_day[day] = per_day.get(day, 0) + minutes
            split[name] = split.get(name, 0) + minutes
    if approved:
        reviewed = sum(int(item["minutes"]) for period in approved for item in period["projects"])
        source = "cierre parcial" if moved or session_minutes(session) > reviewed else "cierre"
    return per_day, [{"project": name, "minutes": minutes} for name, minutes in split.items() if minutes], source


def sessions_between(deep_work, start, end, depth=0):
    """Deep Work's sessions that began in [start, end). It answers at most 200 (the oldest): a full answer is split
    in halves and merged, so a busy stretch never drops its latest sessions."""
    listed = deep_work.sessions(local_iso(start), local_iso(end))
    if not listed.get("ok") or len(listed.get("sessions") or []) < LIST_LIMIT or depth >= 8:
        return listed
    middle = start + (end - start) / 2
    halves = [sessions_between(deep_work, start, middle, depth + 1), sessions_between(deep_work, middle, end, depth + 1)]
    bad = next((half for half in halves if not half.get("ok")), None)
    if bad:
        return bad
    seen, merged = set(), []
    for item in halves[0]["sessions"] + halves[1]["sessions"]:
        if item["id"] not in seen:
            seen.add(item["id"])
            merged.append(item)
    return dict(listed, sessions=merged)


def week_bounds(day):
    monday = day - timedelta(days=day.weekday())
    # Each local midnight on its own: a week with a clock change is 167 or 169 hours long.
    start = datetime.combine(monday, dtime()).astimezone()
    return monday, start, datetime.combine(monday + timedelta(days=7), dtime()).astimezone()


def week(deep_work, store, day=None, logs=LOG_FOLDER):
    """Hours per project, per day and plan vs done for the week (Monday to Sunday) holding ``day``."""
    monday, start, end = week_bounds(day or date.today())
    # Deep Work lists sessions by start; one that began before this week (late on Sunday, or resumed days later)
    # can still have stretches inside it, so look back and keep what overlaps.
    listed = sessions_between(deep_work, start - timedelta(days=LOOKBACK_DAYS), end)
    if not listed.get("ok"):
        return {"ok": False, "error": listed.get("error", "unavailable")}
    days = {monday + timedelta(days=offset) for offset in range(7)}
    state = store.read()["sessions"]
    known = projects()
    sessions, inside = [], {}
    for item in listed["sessions"]:
        if not item.get("endedAt"):
            continue
        parts = week_split(item, state.get(item["id"], {}), known, days)
        if parts[0]:
            sessions.append(item)
            inside[item["id"]] = parts
    by_project, by_day, sources, closes = {}, {}, {}, {"done": 0, "pending": 0, "skipped": 0}
    rows = []
    for session in sessions:
        entry = state.get(session["id"], {})
        per_day, split, source = inside[session["id"]]
        in_week = sum(per_day.values())
        sources[source] = sources.get(source, 0) + 1
        status = "pending" if outdated(session, entry) else (entry.get("close") or {}).get("status", "pending")
        closes["done" if status == "done" else "skipped" if status == "skipped" else "pending"] += 1
        for day, value in per_day.items():
            day_entry = by_day.setdefault(day.isoformat(), {"day": day.isoformat(), "minutes": 0, "sessions": 0})
            day_entry["minutes"] += value
            day_entry["sessions"] += 1
        for item in split:
            if not item["minutes"]:
                continue
            project = by_project.setdefault(item["project"], {"project": item["project"], "minutes": 0, "sessions": 0})
            project["minutes"] += item["minutes"]
            project["sessions"] += 1
        result = entry.get("result") or {}
        verdict = week_verdict(session, result, days)
        rows.append({"id": session["id"], "objective": session["objective"], "kind": session["kind"],
                     "startedAt": session["startedAt"], "endedAt": session["endedAt"], "minutes": in_week,
                     "projects": split, "source": source, "close": status, "plan": verdict,
                     "summary": result.get("summary")})
    plan = {"tasks": 0, "done": 0, "partial": 0, "notDone": 0, "untouched": 0, "estimateMinutes": 0, "realMinutes": 0,
            "daysWithLog": 0}
    for offset in range(7):
        log = day_log(monday + timedelta(days=offset), logs)
        if not log:
            continue
        plan["daysWithLog"] += 1
        for task in log.get("tasks", []):
            if not task.get("inToday"):
                continue
            plan["tasks"] += 1
            plan["estimateMinutes"] += task.get("estimateMinutes") or 0
            plan["realMinutes"] += task.get("realMinutes") or 0
            outcome = task.get("outcome")
            key = {"hecha": "done", "parcial": "partial", "no hecha": "notDone"}.get(outcome, "untouched")
            plan[key] += 1
    verdicts = {}
    for row in rows:
        if row["plan"]:
            verdicts[row["plan"]] = verdicts.get(row["plan"], 0) + 1
    return {
        "ok": True, "week": monday.isoformat(), "from": local_iso(start), "to": local_iso(end),
        "totalMinutes": sum(sum(inside[item["id"]][0].values()) for item in sessions),
        "deepMinutes": sum(sum(inside[item["id"]][0].values()) for item in sessions if item["kind"] == "deep"),
        "byProject": sorted(by_project.values(), key=lambda item: -item["minutes"]),
        "byDay": [by_day[key] for key in sorted(by_day)],
        "attributionSources": sources, "closes": closes, "sessionVerdicts": verdicts, "plan": plan, "sessions": rows,
        "open": listed["sessions"][-1]["id"] if listed["sessions"] and not listed["sessions"][-1].get("endedAt") else None,
    }


def hours(minutes):
    return "%d h %02d min" % divmod(int(minutes), 60) if minutes >= 60 else "%d min" % minutes


def markdown(value):
    """The weekly report as short Markdown (for the chat or a Notion page)."""
    plan = value["plan"]
    lines = ["# Semana del %s" % value["week"], "",
             "**Foco:** %s en %d sesiones (%s profundo)." % (hours(value["totalMinutes"]), len(value["sessions"]),
                                                          hours(value["deepMinutes"])), "", "## Por proyecto", ""]
    for item in value["byProject"]:
        lines.append("- %s: %s (%d sesiones)" % (item["project"], hours(item["minutes"]), item["sessions"]))
    if not value["byProject"]:
        lines.append("- Sin sesiones terminadas.")
    lines += ["", "## Por día", ""]
    lines += ["- %s: %s, %d sesiones" % (item["day"], hours(item["minutes"]), item["sessions"]) for item in value["byDay"]]
    lines += ["", "## Plan frente a hecho", ""]
    if plan["daysWithLog"]:
        lines.append("- Tareas planificadas: %d · hechas %d · parciales %d · no hechas %d · sin tocar %d"
                     % (plan["tasks"], plan["done"], plan["partial"], plan["notDone"], plan["untouched"]))
        lines.append("- Estimado %s frente a real %s (registro del organizador, %d días)"
                     % (hours(plan["estimateMinutes"]), hours(plan["realMinutes"]), plan["daysWithLog"]))
    else:
        lines.append("- No hay registro del organizador esta semana.")
    if value["sessionVerdicts"]:
        lines.append("- Objetivo de las sesiones: " + ", ".join("%s %d" % item for item in sorted(value["sessionVerdicts"].items())))
    closes = value["closes"]
    lines += ["", "**Cierres:** %d hechos, %d pendientes, %d omitidos." % (closes["done"], closes["pending"], closes["skipped"])]
    estimated = {key: count for key, count in value["attributionSources"].items() if key != "cierre"}
    if estimated:
        lines.append("Minutos sin cierre atribuidos por: " + ", ".join("%s %d" % item for item in sorted(estimated.items())) + ".")
    return "\n".join(lines)
