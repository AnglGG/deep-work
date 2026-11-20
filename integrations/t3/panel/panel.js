// Deep Work panel for T3. Talks only to the local bridge (same origin, per-process token).
"use strict";
const token = document.querySelector('meta[name="dw-token"]').content;
const $ = (id) => document.getElementById(id);
let state = null, fetchedAt = 0, tasks = [], tasksAt = 0, minutes = 60, minutesChosen = false, minutesFromTask = false, kind = "deep", weekDate = null, busy = false;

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

async function act(button, call, done) {
  if (busy) return;
  busy = true;
  if (button) button.disabled = true;
  try { const value = await call(); if (done) done(value); await refresh(); }
  catch (error) { notice(error.message, "error"); if (error.code === "pair_t3") show("settings"); }
  finally { busy = false; if (button) button.disabled = false; }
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

function fillTasks() {
  const select = $("task"), current = select.value;
  const today = tasks.filter((task) => task.today), rest = tasks.filter((task) => !task.today);
  const group = (label, list) => {
    const element = document.createElement("optgroup");
    element.label = label;
    element.append(...list.map((task) => new Option(task.title + (task.project ? " · " + task.project : "") + (task.estimateMinutes ? " · " + task.estimateMinutes + " min" : ""), task.id)));
    return element;
  };
  select.replaceChildren(new Option(tasks.length ? "Sin tarea" : "Sin tareas abiertas en Deep Work", ""),
    ...(today.length ? [group("Hoy", today)] : []), ...(rest.length ? [group("Otras", rest)] : []));
  select.value = tasks.some((task) => task.id === current) ? current : "";
  // The chosen task disappeared (done elsewhere): undo what it had filled in.
  if (current && !select.value) select.dispatchEvent(new Event("change"));
}

function renderLinks() {
  const links = $("links");
  const dw = state.deepWork.available, t3 = state.t3;
  const t3Text = t3.paired ? "T3 vinculado" : t3.expired ? "Vinculación caducada" : t3.rejected ? "T3 rechazó la vinculación" : "T3 sin vincular";
  links.replaceChildren(
    Object.assign(document.createElement("span"), { className: dw ? "" : "off", textContent: dw ? "Deep Work abierto" : "Deep Work no disponible" }),
    Object.assign(document.createElement("span"), { className: t3.paired ? "" : "off", textContent: t3Text }));
}

function renderFocus() {
  const blocked = $("blocked"), form = $("start-form"), active = $("active");
  if (!state.deepWork.available) {
    blocked.hidden = false;
    blocked.replaceChildren(Object.assign(document.createElement("p"), { textContent: state.deepWork.message }),
      Object.assign(document.createElement("p"), { className: "muted", textContent: "El panel se actualiza solo cuando Deep Work vuelva a responder." }));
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
  $("active-detail").textContent = session.task ? "Tarea: " + session.task.title : "";
  if (document.activeElement !== $("active-project")) fillProjects($("active-project"), session.project);
  $("pause").hidden = session.phase !== "running";
  $("resume").hidden = session.phase !== "paused";
  const settings = state.settings;
  $("finish-hint").textContent = !settings.autoClose ? "Al terminar, el cierre queda pendiente aquí." :
    state.t3.paired ? "Al terminar se abrirá el cierre en T3." : "Vincula T3 en Ajustes para que el cierre se abra solo.";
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
    case "failed": return close.repair ? "No se abrió: hay que vincular T3." : "No se abrió: " + (close.error || "error de T3") + ".";
    case "done": return "Cerrado" + (row.result && row.result.plan ? " · objetivo " + row.result.plan : "");
    case "skipped": return "Omitido";
    case "short": return "Sesión corta: no se cierra sola";
    default: return close.status;
  }
}

function closingItem(row) {
  const item = document.createElement("li");
  item.className = "closing";
  item.dataset.status = row.close.status;
  const head = document.createElement("header");
  head.append(Object.assign(document.createElement("h3"), { textContent: row.objective || "Deep work" }),
    Object.assign(document.createElement("span"), { className: "meta", textContent: (isToday(row.startedAt) ? "Hoy" : day(row.startedAt)) + " · " + time(row.startedAt) + "–" + time(row.endedAt) + " · " + row.minutes + " min" + (row.project ? " · " + row.project : "") }));
  item.append(head, Object.assign(document.createElement("p"), { className: "status", textContent: statusText(row) }));
  if (row.result && row.result.summary) item.append(Object.assign(document.createElement("p"), { className: "summary", textContent: row.result.summary }));
  const actions = document.createElement("div");
  actions.className = "actions";
  const status = row.close.status;
  if (status === "failed" && row.close.repair) actions.append(button("Vincular T3", () => show("settings")));
  if (status === "launched" && row.close.environmentId) {
    const link = Object.assign(document.createElement("a"), { textContent: "Ir al hilo", className: "button",
      href: "t3-thread://v2/" + encodeURIComponent(row.close.environmentId) + "/" + encodeURIComponent(row.close.threadId) });
    actions.append(link);
  }
  if (["pending", "failed", "short", "skipped"].includes(status)) {
    const label = status === "failed" ? "Reintentar en T3" : row.close.extended ? "Actualizar en T3" : "Cerrar en T3";
    actions.append(button(label, (event) => act(event.target, () => api("/api/sessions/" + encodeURIComponent(row.id) + "/close", {}),
      () => notice("Cierre abierto en T3. Lo encontrarás en el proyecto " + projectName() + "."))));
  }
  if (["pending", "failed", "short"].includes(status)) {
    actions.append(button("Omitir", (event) => act(event.target, () => api("/api/sessions/" + encodeURIComponent(row.id) + "/skip", {}))));
  }
  if (actions.childElementCount) item.append(actions);
  return item;
}

function projectName() {
  const path = state.settings.closeProjectPath || "";
  return "«" + path.split("/").filter(Boolean).pop() + "»";
}

function button(label, handler) {
  const element = Object.assign(document.createElement("button"), { type: "button", textContent: label });
  element.addEventListener("click", handler);
  return element;
}

function renderClosings() {
  const rows = state.closings || [];
  const main = rows.filter((row) => ["pending", "failed", "launching", "launched"].includes(row.close.status) || (row.close.status === "done" && isToday(row.endedAt)));
  const others = rows.filter((row) => !main.includes(row));
  $("closings").replaceChildren(...main.map(closingItem));
  $("closings-empty").hidden = main.length > 0;
  $("others").hidden = !others.length;
  $("others-summary").textContent = "Otras sesiones de la semana (" + others.length + ")";
  $("closings-others").replaceChildren(...others.map(closingItem));
}

function renderSettings() {
  const t3 = state.t3, settings = state.settings;
  $("pair-status").textContent = t3.paired ? "Vinculado" + (t3.pairedAt ? " desde el " + day(t3.pairedAt) : "") + (t3.reachable ? "." : ". T3 no responde ahora mismo.") :
    t3.expired ? "La vinculación caducó: crea un enlace nuevo." : t3.rejected ? "T3 ya no acepta esta vinculación: crea un enlace nuevo." : "Necesario una sola vez para que T3 abra los cierres solo.";
  $("pair-steps").hidden = $("pair-form").hidden = t3.paired;
  $("unpair").hidden = !t3.paired;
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

async function loadTasks() {
  try { tasks = (await api("/api/tasks")).tasks; tasksAt = Date.now(); fillTasks(); } catch { tasks = []; tasksAt = 0; fillTasks(); }
}

async function loadWeek() {
  const body = $("week-body");
  try {
    const week = (await api("/api/week" + (weekDate ? "?date=" + weekDate : ""))).week;
    weekDate = week.week;
    renderWeek(week);
  } catch (error) { body.replaceChildren(Object.assign(document.createElement("p"), { className: "muted", textContent: error.message })); }
}

function renderWeek(week) {
  const monday = new Date(week.week + "T12:00:00");
  $("week-title").textContent = "Semana del " + monday.toLocaleDateString("es-ES", { day: "numeric", month: "long" });
  const stats = document.createElement("div");
  stats.className = "stats";
  const stat = (value, label) => { const box = document.createElement("div"); box.className = "stat"; box.append(Object.assign(document.createElement("b"), { textContent: value }), Object.assign(document.createElement("span"), { textContent: label })); return box; };
  stats.append(stat(hours(week.totalMinutes), "de foco"), stat(String(week.sessions.length), "sesiones"), stat(week.closes.done + "/" + week.sessions.length, "cerradas"));
  const max = Math.max(1, ...week.byProject.map((item) => item.minutes));
  const bars = (list, label, value) => {
    const element = document.createElement("ol");
    element.className = "bars";
    element.append(...list.map((item) => {
      const row = document.createElement("li"), bar = document.createElement("span"), fill = document.createElement("i");
      bar.className = "bar"; fill.style.width = Math.round(100 * value(item) / max) + "%"; bar.append(fill);
      row.append(Object.assign(document.createElement("span"), { textContent: label(item) }), bar, Object.assign(document.createElement("span"), { className: "value", textContent: hours(value(item)) }));
      return row;
    }));
    return element;
  };
  const plan = week.plan, planList = document.createElement("ul");
  planList.className = "plan";
  const line = (text) => planList.append(Object.assign(document.createElement("li"), { textContent: text }));
  if (plan.daysWithLog) {
    line(plan.tasks + " tareas planificadas: " + plan.done + " hechas, " + plan.partial + " parciales, " + plan.notDone + " no hechas, " + plan.untouched + " sin tocar.");
    line("Estimado " + hours(plan.estimateMinutes) + " frente a real " + hours(plan.realMinutes) + ".");
  } else line("Sin registro del organizador esta semana.");
  const verdicts = Object.entries(week.sessionVerdicts);
  if (verdicts.length) line("Objetivo de las sesiones: " + verdicts.map(([name, count]) => name + " " + count).join(", ") + ".");
  const pending = week.closes.pending;
  if (pending) line(pending + " sesiones sin cerrar: sus minutos se atribuyen por el proyecto elegido al empezar o por su tarea.");
  const title = (text) => Object.assign(document.createElement("h2"), { textContent: text });
  const days = week.byDay.map((item) => ({ ...item, label: day(item.day + "T12:00:00") }));
  $("week-body").replaceChildren(stats, title("Por proyecto"),
    week.byProject.length ? bars(week.byProject, (item) => item.project, (item) => item.minutes) : Object.assign(document.createElement("p"), { className: "muted", textContent: "Sin sesiones terminadas." }),
    title("Por día"), bars(days, (item) => item.label, (item) => item.minutes), title("Plan frente a hecho"), planList);
}

function show(view) {
  for (const name of ["focus", "week", "settings"]) $("view-" + name).hidden = name !== view;
  for (const element of document.querySelectorAll("nav button")) element.setAttribute("aria-pressed", String(element.dataset.view === view));
  if (view === "week") loadWeek();
}

function choose(group, attribute, value) {
  for (const element of document.querySelectorAll(group + " button")) element.setAttribute("aria-pressed", String(element.dataset[attribute] === String(value)));
}

document.querySelectorAll("nav button").forEach((element) => element.addEventListener("click", () => show(element.dataset.view)));
$("durations").addEventListener("click", (event) => {
  const value = event.target.dataset && event.target.dataset.minutes;
  if (!value) return;
  minutes = Number(value); minutesChosen = true; minutesFromTask = false; $("minutes").value = value; choose("#durations", "minutes", value);
});
$("minutes").addEventListener("input", () => { minutes = Number($("minutes").value); minutesChosen = true; minutesFromTask = false; choose("#durations", "minutes", minutes); });
document.querySelectorAll(".kind button").forEach((element) => element.addEventListener("click", () => { kind = element.dataset.kind; choose(".kind", "kind", kind); }));
$("task").addEventListener("change", () => {
  const task = tasks.find((item) => item.id === $("task").value);
  if (task && task.project) { fillProjects($("project"), task.project); $("project").dataset.auto = "1"; }
  else if ($("project").dataset.auto) { $("project").value = ""; delete $("project").dataset.auto; }
  // The task's estimate only fills in a duration Ángel has not chosen himself.
  if (!minutesChosen && (task && task.estimateMinutes || minutesFromTask)) {
    minutesFromTask = Boolean(task && task.estimateMinutes);
    minutes = minutesFromTask ? Math.min(480, task.estimateMinutes) : 60;
    $("minutes").value = minutes; choose("#durations", "minutes", minutes);
  }
  $("objective").placeholder = task ? task.title : "Opcional: si eliges tarea, se usa su nombre";
});
$("project").addEventListener("change", () => { $("project").dataset.touched = "1"; delete $("project").dataset.auto; });
$("start-form").addEventListener("submit", (event) => {
  event.preventDefault();
  if (!Number.isInteger(minutes) || minutes < 1 || minutes > 480) { notice("La duración va de 1 a 480 minutos.", "error"); return; }
  act($("start"), () => api("/api/focus/start", { minutes, objective: $("objective").value, kind, task: $("task").value || null, project: $("project").value || null }), (value) => {
    // The next session starts clean: no task, objective or project carried over from this one.
    $("objective").value = ""; $("task").value = ""; $("project").value = "";
    delete $("project").dataset.touched; delete $("project").dataset.auto;
    // A duration taken from the task does not carry over to the next session.
    if (minutesFromTask) { minutes = 60; $("minutes").value = minutes; choose("#durations", "minutes", minutes); }
    minutesChosen = minutesFromTask = false;
    $("objective").placeholder = "Opcional: si eliges tarea, se usa su nombre";
    if (value.warning === "calendar_block_failed") notice("Foco en marcha. No se pudo crear el bloque en el calendario.", "error");
  });
});
const shown = () => ({ session: state.focus.active && state.focus.active.id });
$("pause").addEventListener("click", (event) => act(event.target, () => api("/api/focus/pause", shown())));
$("resume").addEventListener("click", (event) => act(event.target, () => api("/api/focus/resume", shown())));
$("finish").addEventListener("click", (event) => act(event.target, () => api("/api/focus/finish", shown()), () => {
  notice(state.settings.autoClose && state.t3.paired ? "Sesión terminada. Abriendo el cierre en T3…" : "Sesión terminada. Tienes el cierre pendiente abajo.");
  loadTasks();
}));
$("active-project").addEventListener("change", (event) => act(null, () => api("/api/sessions/" + encodeURIComponent(state.focus.active.id) + "/project", { project: event.target.value })));
$("pair-form").addEventListener("submit", (event) => {
  event.preventDefault();
  act(event.submitter, () => api("/api/pair", { link: $("pair-link").value }), () => { $("pair-link").value = ""; notice("T3 vinculado. Los cierres se abrirán solos."); });
});
$("unpair").addEventListener("click", (event) => act(event.target, () => api("/api/unpair", {})));
$("settings-form").addEventListener("submit", (event) => {
  event.preventDefault();
  act(event.submitter, () => api("/api/settings", { autoClose: $("auto-close").checked, minCloseMinutes: Number($("min-minutes").value), closeProjectPath: $("close-project").value.trim() }), () => notice("Ajustes guardados."));
});
$("prev-week").addEventListener("click", () => { const d = new Date(weekDate + "T12:00:00"); d.setDate(d.getDate() - 7); weekDate = d.toISOString().slice(0, 10); loadWeek(); });
$("next-week").addEventListener("click", () => { const d = new Date(weekDate + "T12:00:00"); d.setDate(d.getDate() + 7); weekDate = d.toISOString().slice(0, 10); loadWeek(); });

refresh();
$("reload-tasks").addEventListener("click", () => loadTasks());
setInterval(() => { if (!document.hidden) refresh(); }, 4000);
setInterval(tick, 1000);
document.addEventListener("visibilitychange", () => { if (!document.hidden) { refresh(); loadTasks(); } });
