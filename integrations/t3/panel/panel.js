// Deep Work panel for T3. Talks only to the local bridge (same origin, per-process token).
"use strict";
const token = document.querySelector('meta[name="dw-token"]').content;
const $ = (id) => document.getElementById(id);
let state = null, fetchedAt = 0, tasks = [], tasksAt = 0, minutes = 60, minutesChosen = false, minutesFromTask = false, kind = "deep", weekDate = null;

async function api(path, body) {
  const options = { headers: { "X-Deep-Work-Token": token } };
  if (body !== undefined) {
    options.method = "POST";
    options.headers["Content-Type"] = "application/json";
    options.body = JSON.stringify(body);
  }
  let response;
  try { response = await fetch(path, options); } catch { throw new Error("El puente local no responde. Vuelve a abrir el panel desde T3."); }
  const value = await response.json().catch(() => ({ ok: false, message: "Respuesta no válida del puente." }));
  if (!value.ok) { const error = new Error(value.message || "No se pudo completar."); error.code = value.error; throw error; }
  return value;
}

function notice(text, tone) {
  const box = $("notice");
  box.hidden = !text;
  box.textContent = text || "";
  box.dataset.tone = tone || "info";
  clearTimeout(notice.timer);
  if (text && tone !== "error") notice.timer = setTimeout(() => { box.hidden = true; }, 6000);
}

// One action at a time per lane: the focus controls never wait for a closing that T3 is slow to open.
const busyLanes = new Set();
async function act(button, call, done, lane = "focus") {
  if (busyLanes.has(lane)) return;
  busyLanes.add(lane);
  if (button) button.disabled = true;
  try { const value = await call(); if (done) done(value); await refresh(); }
  catch (error) { notice(error.message, "error"); }
  finally { busyLanes.delete(lane); if (button) button.disabled = false; }
}

const clockText = (ms) => {
  const total = Math.max(0, Math.round(ms / 1000)), h = Math.floor(total / 3600), m = Math.floor(total / 60) % 60, s = total % 60;
  return (h ? h + ":" + String(m).padStart(2, "0") : String(m)) + ":" + String(s).padStart(2, "0");
};
const hours = (min) => min >= 60 ? Math.floor(min / 60) + " h " + String(min % 60).padStart(2, "0") + " min" : min + " min";
const time = (iso) => new Date(iso).toLocaleTimeString("es-ES", { hour: "2-digit", minute: "2-digit" });
const day = (iso) => new Date(iso).toLocaleDateString("es-ES", { weekday: "short", day: "numeric", month: "short" });
const isToday = (iso) => new Date(iso).toDateString() === new Date().toDateString();

function fillProjects(select, chosen) {
  const names = state.projects;
  const options = [["", "Sin asignar"], ...names.map((name) => [name, name])];
  if (chosen && !names.includes(chosen)) options.push([chosen, chosen]);
  select.replaceChildren(...options.map(([value, label]) => new Option(label, value, false, value === (chosen || ""))));
}

// Keep the selection across refreshes. The app validates all ids before it starts a block.
const chosenTasks = new Map();
function fillTasks() {
  const select = $("task"), available = tasks.filter((task) => !chosenTasks.has(task.id));
  const today = available.filter((task) => task.today), rest = available.filter((task) => !task.today);
  const group = (label, list) => {
    const element = document.createElement("optgroup");
    element.label = label;
    element.append(...list.map((task) => new Option(task.title + (task.project ? " · " + task.project : "") + (task.estimateMinutes ? " · " + task.estimateMinutes + " min" : ""), task.id)));
    return element;
  };
  select.replaceChildren(new Option(available.length ? "Añadir tarea…" : "Sin más tareas abiertas", ""),
    ...(today.length ? [group("Hoy", today)] : []), ...(rest.length ? [group("Otras", rest)] : []));
  select.disabled = !available.length || chosenTasks.size >= 30;
}

function renderLinks() {
  const dw = state.deepWork.available, t3 = state.t3;
  $("link-deep-work").textContent = dw ? "Deep Work abierto" : "Deep Work no disponible";
  $("link-deep-work").dataset.state = dw ? "on" : "off";
  $("link-t3").textContent = t3.ready ? "T3 conectado" : !t3.cli ? "Falta el comando t3" : "T3 no responde";
  $("link-t3").dataset.state = t3.ready ? "on" : "off";
}

function renderFocus() {
  const blocked = $("blocked"), form = $("start-form"), active = $("active");
  if (!state.deepWork.available) {
    blocked.hidden = false;
    $("blocked-message").textContent = state.deepWork.message;
    form.hidden = active.hidden = true;
    return;
  }
  blocked.hidden = true;
  const session = state.focus.active;
  form.hidden = !!session;
  active.hidden = !session;
  if (!session) return;
  active.dataset.phase = session.phase;
  $("active-objective").textContent = session.objective || "Deep work";
  $("active-meta").textContent = (session.kind === "deep" ? "Profundo" : "Ligero") + " · desde " + time(session.startedAt) + (session.phase === "paused" ? " · en pausa" : "");
  const others = (session.blockTasks || []).filter((task) => task.id !== session.task?.id);
  $("active-detail").textContent = [session.task?.title, ...others.map((task) => task.title)].filter(Boolean).join(" · ");
  if (document.activeElement !== $("active-project")) fillProjects($("active-project"), session.project);
  $("pause").hidden = session.phase !== "running";
  $("resume").hidden = session.phase !== "paused";
  const settings = state.settings;
  const shortNow = (session.elapsedMs || 0) < settings.minCloseMinutes * 60000;
  $("finish-hint").textContent = !settings.autoClose ? "Al terminar, el cierre queda pendiente aquí." :
    shortNow ? "Con menos de " + settings.minCloseMinutes + " min de foco, el cierre no se abre solo: podrás abrirlo aquí." :
    state.t3.ready ? "Al terminar se abrirá el cierre en T3." : "T3 no responde ahora: si sigue así al terminar, el cierre quedará pendiente aquí.";
  tick();
}

function tick() {
  const session = state && state.focus && state.focus.active;
  if (!session) return;
  const running = session.phase === "running", drift = running ? Date.now() - fetchedAt : 0;
  // In overtime the clock shows the time past the target, with a «+».
  if (session.overtimeFromMs != null) { $("clock").textContent = "+" + clockText(session.elapsedMs + drift - session.overtimeFromMs); return; }
  const value = session.mode === "timer" && session.remainingMs != null ? session.remainingMs - drift : session.elapsedMs + drift;
  $("clock").textContent = clockText(value);
}

function statusText(row) {
  const close = row.close;
  switch (close.status) {
    case "pending": return close.extended ? "Se reanudó después del cierre: hay que actualizarlo" : "Pendiente de cerrar";
    case "launching": return "Abriendo el cierre en T3…";
    case "launched": return "Abierto en T3, en el proyecto " + projectName() + (close.threadTitle ? ": «" + close.threadTitle + "»" : "") + ". Revisa la propuesta allí.";
    case "failed": return close.unavailable ? "No se abrió: T3 Code no estaba abierto." : "No se abrió: " + (close.error || "error de T3") + ".";
    case "done": return close.notionPending ? "Resumen guardado · Notion pendiente (" + close.notionPending + ")" : "Cerrado" + (row.result && row.result.plan ? " · objetivo " + row.result.plan : "");
    case "skipped": return "Omitido";
    case "short": return "Sesión corta: no se cierra sola";
    default: return close.status;
  }
}

// A copy of an HTML <template>, with ``slot(name)`` for its [data-slot] parts and ``action(name)`` for [data-action].
function fromTemplate(id) {
  const root = $(id).content.firstElementChild.cloneNode(true);
  const find = (selector) => root.matches(selector) ? root : root.querySelector(selector);
  return { root, slot: (name) => find('[data-slot="' + name + '"]'), action: (name) => find('[data-action="' + name + '"]') };
}

// A short session's exact length: «5 s», «9 min 31 s» (so 9:31 never reads as the 10-minute minimum).
function shortLength(ms) {
  const total = Math.round(ms / 1000), m = Math.floor(total / 60), s = total % 60;
  return m ? m + " min" + (s ? " " + s + " s" : "") : s + " s";
}

function closingItem(row) {
  const view = fromTemplate("tpl-closing"), status = row.close.status;
  view.root.dataset.status = status;
  view.root.dataset.session = row.id;
  view.slot("objective").textContent = row.objective || "Deep work";
  view.slot("meta").textContent = (isToday(row.startedAt) ? "Hoy" : day(row.startedAt)) + " · " + time(row.startedAt) + "–" + time(row.endedAt) + " · " + (status === "short" ? shortLength(row.elapsedMs || 0) : row.minutes + " min") + (row.project ? " · " + row.project : "");
  view.slot("status").textContent = statusText(row);
  const summary = row.result && row.result.summary;
  view.slot("summary").textContent = summary || "";
  view.slot("summary").hidden = !summary;
  const open = view.action("open-thread"), close = view.action("close"), skip = view.action("skip");
  // T3's own thread link (from its CLI): opens the thread in the desktop app.
  open.hidden = !((status === "launched" || (status === "done" && row.close.notionPending)) && row.close.link);
  if (!open.hidden) open.href = row.close.link;
  const notionOnly = status === "done" && row.close.notionPending;
  close.hidden = !(["pending", "failed", "short", "skipped"].includes(status) || notionOnly);
  close.textContent = notionOnly ? "Revisar Notion pendiente" : status === "failed" ? "Reintentar en T3" : row.close.extended ? "Actualizar en T3" : "Cerrar en T3";
  close.addEventListener("click", (event) => act(event.currentTarget, () => api("/api/sessions/" + encodeURIComponent(row.id) + "/close", {}),
    () => notice("Cierre abierto en T3. Lo encontrarás en el proyecto " + projectName() + "."), "closing:" + row.id));
  skip.hidden = !["pending", "failed", "short"].includes(status);
  skip.addEventListener("click", (event) => act(event.currentTarget, () => api("/api/sessions/" + encodeURIComponent(row.id) + "/skip", {}), null, "closing:" + row.id));
  view.slot("actions").hidden = open.hidden && close.hidden && skip.hidden;
  return view.root;
}

function projectName() {
  const path = state.settings.closeProjectPath || "";
  return "«" + path.split("/").filter(Boolean).pop() + "»";
}

let closingsShown = null;
function renderClosings() {
  const rows = state.closings || [];
  // Rebuilt only when something changed: a refresh never takes away the button under the keyboard focus.
  const key = JSON.stringify(rows);
  if (key === closingsShown) return;
  closingsShown = key;
  // When it must be rebuilt, the focused action comes back on the same row (by session id and action).
  const focused = document.activeElement && document.activeElement.closest("[data-session]");
  const keep = focused && { id: focused.dataset.session, action: document.activeElement.dataset.action };
  const main = rows.filter((row) => ["pending", "failed", "launching", "launched"].includes(row.close.status) || (row.close.status === "done" && (isToday(row.endedAt) || row.close.notionPending)));
  const others = rows.filter((row) => !main.includes(row));
  $("closings").replaceChildren(...main.map(closingItem));
  $("closings-empty").hidden = main.length > 0;
  $("others").hidden = !others.length;
  $("others-summary").textContent = "Otras sesiones de la semana (" + others.length + ")";
  $("closings-others").replaceChildren(...others.map(closingItem));
  if (keep && keep.action) {
    const row = [...document.querySelectorAll("[data-session]")].find((item) => item.dataset.session === keep.id);
    const target = row && row.querySelector('[data-action="' + keep.action + '"]');
    if (target && !target.hidden) target.focus();
  }
}

function renderSettings() {
  const t3 = state.t3, settings = state.settings;
  $("t3-status").textContent = t3.ready ? "Conectado: los cierres se abren solos, sin vincular nada." :
    !t3.cli ? "No encuentro el comando t3. Abre T3 Code una vez y se instalará solo." : "T3 Code no responde. Ábrelo y el panel se conectará solo.";
  const form = $("settings-form");
  if (!form.contains(document.activeElement)) {
    $("auto-close").checked = settings.autoClose;
    $("min-minutes").value = settings.minCloseMinutes;
    $("close-project").value = settings.closeProjectPath;
  }
}

async function refresh() {
  try {
    state = (await api("/api/state"));
    fetchedAt = Date.now();
  } catch (error) { notice(error.message, "error"); return; }
  renderLinks();
  renderFocus();
  renderClosings();
  renderSettings();
  if (!$("start-form").hidden && document.activeElement !== $("project") && !$("project").dataset.touched) fillProjects($("project"), $("project").value);
  // Tasks follow Deep Work: reloaded when it answers again (opened after the panel) and every minute while choosing.
  const available = state.deepWork && state.deepWork.available;
  if (available && (!tasksAt || Date.now() - tasksAt > 60000) && document.activeElement !== $("task")) loadTasks();
  if (!available) tasksAt = 0;
}

let taskRequest = 0;
async function loadTasks() {
  const request = ++taskRequest;
  try {
    const result = await api("/api/tasks");
    if (request !== taskRequest) return;
    tasks = result.tasks;
    tasksAt = Date.now();
    const available = new Map(tasks.map((task) => [task.id, task]));
    const missing = [];
    for (const [id, task] of chosenTasks) {
      if (available.has(id)) chosenTasks.set(id, available.get(id));
      else { chosenTasks.delete(id); missing.push(task.title); }
    }
    if (missing.length) notice("Ya no están en la lista. Revisa el bloque antes de empezar. " + missing.join(", "), "error");
    renderSelection();
  } catch (error) {
    if (request !== taskRequest) return;
    tasksAt = 0;
    notice(error.message, "error");
  }
}

// Only the latest request paints: an earlier week answering late never takes the view back.
let weekRequest = 0;
async function loadWeek() {
  const request = ++weekRequest;
  try {
    const week = (await api("/api/week" + (weekDate ? "?date=" + weekDate : ""))).week;
    if (request !== weekRequest) return;
    weekDate = week.week;
    renderWeek(week);
  } catch (error) {
    if (request !== weekRequest) return; $("week-message").textContent = error.message; $("week-message").hidden = false; $("week-content").hidden = true; }
}

function bars(list, label, value) {
  const max = Math.max(1, ...list.map(value));
  return list.map((item) => {
    const view = fromTemplate("tpl-bar");
    view.slot("label").textContent = label(item);
    view.slot("fill").style.width = Math.round(100 * value(item) / max) + "%";
    view.slot("value").textContent = hours(value(item));
    return view.root;
  });
}

function renderWeek(week) {
  const monday = new Date(week.week + "T12:00:00");
  $("week-title").textContent = "Semana del " + monday.toLocaleDateString("es-ES", { day: "numeric", month: "long" });
  const stats = { total: hours(week.totalMinutes), sessions: String(week.sessions.length), closed: week.closes.done + "/" + week.sessions.length };
  for (const element of document.querySelectorAll("[data-stat]")) element.textContent = stats[element.dataset.stat] || "";
  $("week-projects").replaceChildren(...bars(week.byProject, (item) => item.project, (item) => item.minutes));
  $("week-projects-empty").hidden = week.byProject.length > 0;
  $("week-days").replaceChildren(...bars(week.byDay, (item) => day(item.day + "T12:00:00"), (item) => item.minutes));
  const plan = week.plan, lines = [];
  if (plan.daysWithLog) {
    lines.push(plan.tasks + " tareas planificadas: " + plan.done + " hechas, " + plan.partial + " parciales, " + plan.notDone + " no hechas, " + plan.untouched + " sin tocar.");
    lines.push("Estimado " + hours(plan.estimateMinutes) + " frente a real " + hours(plan.realMinutes) + ".");
  } else lines.push("Sin registro del organizador esta semana.");
  const verdicts = Object.entries(week.sessionVerdicts);
  if (verdicts.length) lines.push("Objetivo de las sesiones: " + verdicts.map(([name, count]) => name + " " + count).join(", ") + ".");
  if (week.closes.pending) lines.push(week.closes.pending + " sesiones sin cerrar: sus minutos se atribuyen por el proyecto elegido al empezar o por su tarea.");
  $("week-plan").replaceChildren(...lines.map((text) => { const view = fromTemplate("tpl-line"); view.slot("text").textContent = text; return view.root; }));
  $("week-message").hidden = true;
  $("week-content").hidden = false;
}

function show(view) {
  for (const name of ["focus", "week", "settings"]) $("view-" + name).hidden = name !== view;
  choose("view", view);
  if (view === "week") loadWeek();
}

// Controls are found by their data-* attribute alone, so a redesign can change the markup around them freely.
function choose(attribute, value) {
  for (const element of document.querySelectorAll("[data-" + attribute + "]")) element.setAttribute("aria-pressed", String(element.dataset[attribute] === String(value)));
}

document.querySelectorAll("[data-view]").forEach((element) => element.addEventListener("click", () => show(element.dataset.view)));
document.addEventListener("click", (event) => {
  const control = event.target.closest && event.target.closest("[data-minutes]");
  if (!control) return;
  const value = control.dataset.minutes;
  minutes = Number(value); minutesChosen = true; minutesFromTask = false; $("minutes").value = value; choose("minutes", value);
});
$("minutes").addEventListener("input", () => { minutes = Number($("minutes").value); minutesChosen = true; minutesFromTask = false; choose("minutes", minutes); });
document.querySelectorAll("[data-kind]").forEach((element) => element.addEventListener("click", () => { kind = element.dataset.kind; choose("kind", kind); }));
$("task").addEventListener("change", () => {
  const task = tasks.find((item) => item.id === $("task").value);
  if (!task) return;
  chosenTasks.set(task.id, task);
  renderSelection();
});
function renderSelection() {
  fillTasks();
  const list = [...chosenTasks.values()], chosen = $("chosen-tasks");
  chosen.hidden = !list.length;
  chosen.replaceChildren(...list.map((item) => {
    const remove = document.createElement("button");
    remove.type = "button";
    remove.textContent = item.title + " ×";
    remove.setAttribute("aria-label", "Quitar del bloque " + item.title);
    remove.addEventListener("click", () => { chosenTasks.delete(item.id); renderSelection(); });
    return remove;
  }));
  const common = list.length && list.every((item) => item.project === list[0].project) ? list[0].project : "";
  if (state && !$("project").dataset.touched) fillProjects($("project"), common);
  const task = list.length === 1 ? list[0] : null;
  // The task's estimate only fills in a duration Ángel has not chosen himself.
  if (!minutesChosen && (task && task.estimateMinutes || minutesFromTask)) {
    minutesFromTask = Boolean(task && task.estimateMinutes);
    minutes = minutesFromTask ? Math.min(480, task.estimateMinutes) : 60;
    $("minutes").value = minutes; choose("minutes", minutes);
  }
  $("objective").placeholder = common || (list.length ? "Bloque de trabajo" : "Opcional");
}
$("project").addEventListener("change", () => { $("project").dataset.touched = "1"; });
$("start-form").addEventListener("submit", (event) => {
  event.preventDefault();
  if (!Number.isInteger(minutes) || minutes < 1 || minutes > 480) { notice("La duración va de 1 a 480 minutos.", "error"); return; }
  act($("start"), () => api("/api/focus/start", { minutes, objective: $("objective").value, kind, tasks: chosenTasks.size ? [...chosenTasks.keys()] : null, project: $("project").value || null }), (value) => {
    // The next session starts clean: no task, objective or project carried over from this one.
    $("objective").value = "";
    delete $("project").dataset.touched;
    chosenTasks.clear();
    renderSelection();
    minutesChosen = minutesFromTask = false;
    if (value.warning === "calendar_block_failed") notice("Foco en marcha. No se pudo crear el bloque en el calendario.", "error");
  });
});
const shown = () => ({ session: state.focus.active && state.focus.active.id });
$("pause").addEventListener("click", (event) => act(event.target, () => api("/api/focus/pause", shown())));
$("resume").addEventListener("click", (event) => act(event.target, () => api("/api/focus/resume", shown())));
$("finish").addEventListener("click", (event) => {
  // A session under the minimum isn't closed on its own: say so instead of announcing a closing.
  const elapsed = (state.focus.active && state.focus.active.elapsedMs) || 0;
  const short = elapsed < (state.settings.minCloseMinutes || 0) * 60000;
  act(event.target, () => api("/api/focus/finish", shown()), (value) => {
  notice((value && typeof value.short === "boolean" ? value.short : short) ? "Sesión terminada. Es corta: no se cierra sola; la tienes en «Otras sesiones» con «Cerrar en T3»."
    : state.settings.autoClose && state.t3.ready ? "Sesión terminada. Abriendo el cierre en T3…" : "Sesión terminada. Tienes el cierre pendiente abajo.");
  loadTasks();
  });
});
$("active-project").addEventListener("change", (event) => act(null, () => api("/api/sessions/" + encodeURIComponent(state.focus.active.id) + "/project", { project: event.target.value })));
$("settings-form").addEventListener("submit", (event) => {
  event.preventDefault();
  act(event.submitter, () => api("/api/settings", { autoClose: $("auto-close").checked, minCloseMinutes: Number($("min-minutes").value), closeProjectPath: $("close-project").value.trim() }), () => notice("Ajustes guardados."));
});
// The arrows move from the week shown; before the first one is known they do nothing.
const moveWeek = (days) => {
  if (!weekDate) return;
  const d = new Date(weekDate + "T12:00:00"); d.setDate(d.getDate() + days); weekDate = d.toISOString().slice(0, 10); loadWeek();
};
$("prev-week").addEventListener("click", () => moveWeek(-7));
$("next-week").addEventListener("click", () => moveWeek(7));

refresh();
$("reload-tasks").addEventListener("click", () => loadTasks());
setInterval(() => { if (!document.hidden) refresh(); }, 4000);
setInterval(tick, 1000);
// The week view stays current while it is on screen (a closing saved meanwhile changes its numbers).
const weekVisible = () => !document.hidden && !$("view-week").hidden;
setInterval(() => { if (weekVisible()) loadWeek(); }, 30000);
document.addEventListener("visibilitychange", () => { if (!document.hidden) { refresh(); loadTasks(); if (weekVisible()) loadWeek(); } });
