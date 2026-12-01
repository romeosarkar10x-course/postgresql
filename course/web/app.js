"use strict";

const byId = (id) => document.getElementById(id);
const element = (tag, text, className) => {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (className) node.className = className;
  return node;
};

const paths = {
  book: "M3 4c3-1 6 0 9 2 3-2 6-3 9-2v14c-3-1-6 0-9 2-3-2-6-3-9-2z M12 6v14",
  scroll: "M6 4h12a2 2 0 0 1 2 2v2h-4V6a2 2 0 0 1 2-2 M16 8v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-2h8v2a2 2 0 0 0 3 2 M6 16V6a2 2 0 0 1 2-2",
  list: "M4 5h16 M4 12h16 M4 19h16",
  flag: "M5 21V4c5-3 9 3 14 0v10c-5 3-9-3-14 0",
  layers: "m12 3 9 5-9 5-9-5z M3 12l9 5 9-5 M3 16l9 5 9-5",
  compass: "M12 2a10 10 0 1 0 0 20 10 10 0 1 0 0-20z M15.8 8.2l-2.1 5.5-5.5 2.1 2.1-5.5z",
  terminal: "M3 4h18v16H3z m3 4 3 3-3 3 m5 0h5", play: "m7 4 12 8-12 8z",
  check: "m3 12 5 5L21 4", reset: "M3 4v6h6 M4 10a8 8 0 1 1 .5 6",
  save: "M4 3h13l4 4v14H4z M8 3v6h8V3 M8 21v-8h9v8",
  table: "M3 4h18v16H3z M3 9h18 M9 9v11 M3 14h18",
  download: "M12 3v12 m-5-5 5 5 5-5 M4 16v5h16v-5",
};

function icon(key) {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  for (const [name, value] of Object.entries({viewBox:"0 0 24 24", class:"icon", fill:"none", stroke:"currentColor", "stroke-width":"1.6", "stroke-linecap":"round", "stroke-linejoin":"round", "aria-hidden":"true"})) {
    svg.setAttribute(name, value);
  }
  const path = document.createElementNS(svg.namespaceURI, "path");
  path.setAttribute("d", paths[key] || paths.book);
  svg.append(path);
  return svg;
}
document.querySelectorAll("[data-icon]").forEach(node => node.replaceWith(icon(node.dataset.icon)));

let quests = [], progress = {}, current, hintCount = 0, navigation = 0;
const results = new Map(), historyByQuest = new Map(), busy = new Map(), draftQueues = new Map();
const dirty = new Set();
const sqlBox = byId("sql"), noteBox = byId("note");
function pref(key, fallback) {
  try { return JSON.parse(localStorage.getItem("night-market:" + key)) ?? fallback; } catch { return fallback; }
}
function storePref(key, value) {
  try { localStorage.setItem("night-market:" + key, JSON.stringify(value)); } catch { /* Server-side drafts still work. */ }
}
async function api(path, body) {
  const options = body === undefined ? {} : {method:"POST", headers:{"Content-Type":"application/json"}, body:JSON.stringify(body)};
  let response;
  try { response = await fetch("/api/" + path, options); }
  catch { throw new Error("Connection lost. Check that the local course service is running, then retry."); }
  const value = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(value.error || value.detail || "Request failed (" + response.status + ").");
  return value;
}
function message(text, kind = "") {
  byId("run-status").textContent = text;
  byId("run-status").dataset.kind = kind;
}
function trackIcon(track) {
  return {"Campaign":"flag","Internals":"layers","Studios":"compass"}[track] || "book";
}
function showNav() {
  const nav = byId("quest-list");
  const open = new Set([...nav.querySelectorAll("details[open]")].map(node => node.dataset.track));
  const focusQuest = document.activeElement?.dataset.quest;
  nav.replaceChildren();
  const count = quests.filter(q => progress[q.id]?.completed).length;
  byId("completed-count").textContent = count + " / " + quests.length;
  byId("course-progress").max = quests.length || 1;
  byId("course-progress").value = count;
  const tracks = [...new Set(["Campaign","Internals","Studios", ...quests.map(q => q.track)])];
  for (const track of tracks) {
    const list = quests.filter(q => q.track === track);
    if (!list.length) continue;
    const group = element("details", null, "track");
    group.dataset.track = track;
    group.open = open.has(track) || current?.track === track;
    const title = element("summary");
    title.append(icon(trackIcon(track)), document.createTextNode(track));
    group.append(title);
    let lastAct;
    for (const q of list) {
      if (q.act !== lastAct) {
        lastAct = q.act;
        group.append(element("div", q.act, "act-name"));
      }
      const done = Boolean(progress[q.id]?.completed);
      const button = element("button", null, "quest-link" + (done ? " done" : ""));
      button.dataset.quest = q.id;
      button.setAttribute("aria-current", String(q.id === current?.id));
      if (done) button.setAttribute("aria-label", q.title + " · completed");
      button.append(element("span", null, "step"), element("span",q.title));
      button.addEventListener("click", () => selectQuest(q, true));
      group.append(button);
    }
    nav.append(group);
  }
  if (focusQuest) [...nav.querySelectorAll("button")].find(b => b.dataset.quest === focusQuest)?.focus({preventScroll:true});
}

function updateCode() {
  const source = sqlBox.value;
  const tokens = /(--[^\n]*|\/\*[\s\S]*?\*\/|'(?:''|[^'])*'|"(?:[^"]|"")*"|\b(?:select|from|where|and|or|not|as|by|order|group|having|join|left|outer|right|inner|on|asc|desc|limit|offset|with|over|partition|case|when|then|else|end|null|is|in|distinct|filter|count|sum|avg|coalesce|create|index|table|begin|commit|rollback|insert|into|update|delete|analyze|explain|set|returning|values|union|all|true|false)\b|\b\d+(?:\.\d+)?\b)/gi;
  const fragment = document.createDocumentFragment();
  let previous = 0;
  for (const match of source.matchAll(tokens)) {
    fragment.append(document.createTextNode(source.slice(previous, match.index)));
    const word = match[0];
    const kind = word.startsWith("--") || word.startsWith("/*") ? "comment" : /^['"]/.test(word) ? "string" : /^\d/.test(word) ? "num" : "key";
    fragment.append(element("span", word, "t-" + kind));
    previous = match.index + word.length;
  }
  fragment.append(document.createTextNode(source.slice(previous) + "\n"));
  byId("syntax").replaceChildren(fragment);
  byId("gutter").textContent = source.split("\n").map((_, i) => i + 1).join("\n") + "\n";
  syncScroll();
}
function syncScroll() {
  byId("gutter").scrollTop = sqlBox.scrollTop;
  byId("syntax").scrollTop = sqlBox.scrollTop;
  byId("syntax").scrollLeft = sqlBox.scrollLeft;
}
function markDirty() {
  if (!current) return;
  const id = current.id;
  progress[id] = {...progress[id], sql:sqlBox.value, note:noteBox.value};
  dirty.add(id);
  byId("save-label").textContent = "Save changes";
  storePref("backup:" + id, {sql:sqlBox.value,note:noteBox.value,lead:progress[id].lead});
  clearTimeout(markDirty.timer);
  markDirty.timer = setTimeout(() => saveDraft(id), 850);
}
async function saveDraft(id, force = false) {
  if (!id || (!dirty.has(id) && !force)) return;
  const data = progress[id] || {};
  const body = {id, sql:data.sql ?? "", note:data.note ?? ""};
  if (data.lead != null) body.lead = data.lead;
  const previous = draftQueues.get(id) || Promise.resolve();
  const send = previous.catch(() => {}).then(() => api("progress", body));
  draftQueues.set(id,send);
  try {
    await send;
    if (progress[id].sql === body.sql && progress[id].note === body.note && progress[id].lead === body.lead) {
      dirty.delete(id);
      storePref("backup:" + id, null);
      if (current?.id === id) byId("save-label").textContent = "Draft saved";
    }
  } catch (e) {
    if (current?.id === id) message("Draft saved in this browser. " + e.message, "error");
  } finally {
    if (draftQueues.get(id) === send) draftQueues.delete(id);
  }
}
function usePane(name) {
  for (const button of document.querySelectorAll("[data-pane]")) {
    const selected = button.dataset.pane === name;
    button.setAttribute("aria-pressed",String(selected));
    byId("pane-" + button.dataset.pane).hidden = !selected;
  }
  if (name === "plans" || name === "runs") loadHistory(name);
}
function empty(target, text, symbol = "table") {
  const wrap = element("div",null,"empty");
  wrap.append(icon(symbol),element("p",text));
  target.replaceChildren(wrap);
}
function renderSchema(tables) {
  const pane = byId("pane-schema"); pane.replaceChildren();
  if (!tables.length) return empty(pane,"This lab has no visible tables.");
  tables.forEach(row => {
    const details = element("details",null,"schema-table");
    const summary = element("summary",row.name);
    const list = element("ul");
    row.columns.forEach(col => {
      const line = element("li");
      line.append(element("span",col.name),element("span",col.type));
      list.append(line);
    });
    details.append(summary,list);
    pane.append(details);
  });
}
async function loadSchema(id) {
  const target = byId("pane-schema");
  empty(target,"Opening schema…");
  try { const schema = await api("schema?id=" + encodeURIComponent(id)); if (current.id === id) renderSchema(schema); }
  catch(e) { if (current.id === id) empty(target,e.message); }
}
function showHints() {
  const hints = current.hints || [];
  byId("hints").replaceChildren(...hints.slice(0,hintCount).map(h => element("li",h)));
  byId("more-hints").hidden = hintCount >= hints.length;
  byId("more-hints").textContent = hintCount ? "Reveal next hint" : "Reveal a hint";
}
function showLeads() {
  const box = byId("leads"), options = current.leads || [];
  box.replaceChildren(); box.hidden = !options.length;
  if (!options.length) return;
  const lead = options.find(o => o.title === progress[current.id]?.lead);
  const buttons = element("div",null,"lead-controls");
  for (const option of options) {
    const button = element("button",option.title,"small");
    button.setAttribute("aria-pressed",String(option === lead));
    button.onclick = () => {
      const id = current.id;
      const untouched = !sqlBox.value.trim() || sqlBox.value === current.starter || options.some(o => o.starter === sqlBox.value);
      if (untouched && option.starter) {sqlBox.value=option.starter;updateCode();}
      progress[id] = {...progress[id],lead:option.title};
      markDirty(); showLeads();
    };
    buttons.append(button);
  }
  box.append(element("label","Choose your lead"),buttons);
  if (lead) box.append(element("p",lead.instruction));
}
function renderRows(data) {
  const pane = byId("pane-results");
  if (!data) return empty(pane,"Run a query to inspect its rows here.");
  pane.replaceChildren();
  if (data.error) return empty(pane,data.error,"terminal");
  const rows = data.rows || [], columns = data.columns || [];
  if (columns.length) {
    const info = rows.length + (rows.length === 1 ? " row" : " rows") + (data.truncated ? " displayed · additional rows omitted" : "");
    pane.append(element("p",info + (typeof data.elapsed_ms === "number" ? " · " + data.elapsed_ms.toFixed(1) + " ms" : ""),"muted"));
    const wrap = element("div",null,"table-scroll");
    const table = element("table"), head = table.createTHead(), headings = head.insertRow(), body = table.createTBody();
    columns.forEach(col => { const th = element("th",col); th.scope="col";headings.append(th);});
    rows.forEach(row => {
      const tr = body.insertRow();
      row.forEach(value => {
        const cell = tr.insertCell();
        cell.textContent = value == null ? "NULL" : typeof value === "object" ? JSON.stringify(value) : String(value);
        if (value == null) cell.className="sql-null";
      });
    });
    wrap.append(table);pane.append(wrap);
  } else if (!data.plan) {
    pane.append(element("p",data.feedback || "Statement completed."));
  } else pane.append(element("p","The execution plan is in Plans."));
}
function renderPlan(data) {
  const node = element("div",null,"plan-snapshot");
  const record = Array.isArray(data.plan) ? data.plan[0] : data.plan;
  if (!record?.Plan) return node;
  const stats = [];
  for (const [key,label] of [["Planning Time","Planning"],["Execution Time","Execution"]]) {
    if (record[key] != null) stats.push(label + " " + record[key] + " ms");
  }
  if (stats.length) node.append(element("p",stats.join(" · "),"muted"));
  const table=element("table"), header=table.createTHead().insertRow(), tbody=table.createTBody();
  ["Node","Est. rows","Actual rows","Loops"].forEach(t=>header.append(element("th",t)));
  function walk(plan,level) {
    const row=tbody.insertRow();
    const name=row.insertCell();name.textContent=plan["Node Type"]+(plan["Relation Name"] ? " · " + plan["Relation Name"] : "");
    name.style.paddingInlineStart=(.5 + Math.min(level,8)*.7)+"rem";
    ["Plan Rows","Actual Rows","Actual Loops"].forEach(k=>row.insertCell().textContent = plan[k] ?? "—");
    (plan.Plans || []).forEach(child=>walk(child,level+1));
  }
  walk(record.Plan,0);
  const wrap=element("div",null,"table-scroll");wrap.append(table);node.append(wrap);
  const full = element("details",null,"plan-full");
  full.append(element("summary","SQL and full plan"),element("pre",data.sql),element("pre",JSON.stringify(record,null,2)));node.append(full);
  return node;
}
function showPlans(id) {
  if (current.id !== id) return;
  const pane = byId("pane-plans"), plans=(historyByQuest.get(id) || []).filter(r=>r.plan);
  if (!plans.length) return empty(pane,"Use Explain to capture a plan. Your two latest plans appear here for comparison.","layers");
  pane.replaceChildren();
  plans.slice(0,2).forEach((plan,i)=>{
    pane.append(element("h4",i===0?"Latest plan":"Previous plan"),renderPlan(plan));
  });
}
function showRuns(id) {
  if (current.id !== id) return;
  const pane = byId("pane-runs"), items = historyByQuest.get(id) || [];
  if (!items.length) return empty(pane,"Recorded queries and their measurements appear here after a run.","book");
  pane.replaceChildren();
  for (const item of items) {
    const line = element("details",null,"plan-full");
    const time = item.at ? new Date(item.at).toLocaleTimeString() : "";
    line.append(element("summary", [time,"Session " + item.session,item.action,typeof item.elapsed_ms === "number" ? item.elapsed_ms.toFixed(1) + " ms" : ""].filter(Boolean).join(" · ")));
    line.append(element("pre",item.sql));
    if (item.rows?.length) line.append(element("p","Sampled result"),element("pre",JSON.stringify({columns:item.columns,rows:item.rows},null,2)));
    if (item.plan) line.append(renderPlan(item));
    pane.append(line);
  }
}
async function loadHistory(pane) {
  const id=current.id;
  const draw = pane === "plans" ? showPlans : showRuns;
  draw(id);
  try { const data = await api("history?id=" + encodeURIComponent(id)); historyByQuest.set(id,data);draw(id); }
  catch(e){ if (current.id===id && !historyByQuest.get(id)?.length) empty(byId("pane-"+pane),e.message); }
}
function showSteps(q) {
  const steps = q.walkthrough || [];
  const fold = byId("steps-details"), list = byId("steps");
  fold.hidden = !steps.length;fold.open = false;list.replaceChildren();
  for (const step of steps) {
    const li = element("li"), session = step.session || "A";
    const description = ["Session " + session,step.action === "explain" ? "Explain" : "Run SQL"];
    if (step.scale) description.push("Use the " + step.scale + " fixture");
    if (step.expectedError) description.push("An error is expected");
    li.append(element("p",description.join(" · ")),element("pre",step.sql));
    const button = element("button","Load step in editor","small");
    button.onclick = () => {
      // Keep existing work when a learner experiments with a supplied step.
      if (sqlBox.value.trim() && sqlBox.value !== q.starter && sqlBox.value !== step.sql &&
          !steps.some(s=>s.sql === sqlBox.value) && !window.confirm("Replace your current editor SQL with this lab step?")) return;
      sqlBox.value = step.sql;
      byId("session").value = session;byId("session").dispatchEvent(new Event("change"));
      updateCode();markDirty();sqlBox.focus();
    };
    li.append(button);list.append(li);
  }
}
function sessionKey(id,session) {return id + ":" + session;}
function controls() {
  const pending = busy.get(sessionKey(current.id,byId("session").value));
  byId("run").disabled = !!pending;
  byId("explain").disabled = !!pending;
  byId("submit").disabled = !!pending;
  byId("cancel").hidden = !pending;
}
async function selectQuest(q, manual = false) {
  if (!q) return;
  if (current && current.id !== q.id) saveDraft(current.id);
  const token = ++navigation;
  current=q;
  storePref("quest",q.id);
  const path = new URL(window.location.href);
  path.hash=encodeURIComponent(q.id);
  try {window.history.replaceState(null,"",path);} catch { /* Some file previews lack history. */ }
  const backup = pref("backup:" + q.id, null);
  if (backup) { progress[q.id]={...progress[q.id],...backup}; dirty.add(q.id); }
  byId("route-track").textContent=q.track;
  byId("route-act").textContent=q.act;
  byId("quest-title").textContent=q.title;
  byId("quest-skill").textContent=q.skill;
  byId("quest-state").textContent=progress[q.id]?.completed ? "Completed" : "";
  byId("scene").textContent=q.scene;byId("task").textContent=q.task;
  byId("lesson").replaceChildren(...q.lesson.map(t=>element("p",t)));
  ["lesson","hint","solution"].forEach(id=>byId(id+"-details").open=false);
  byId("worked").textContent=q.solution;byId("review").textContent=q.review;
  sqlBox.value=progress[q.id]?.sql ?? q.starter ?? "";noteBox.value=progress[q.id]?.note ?? "";
  sqlBox.scrollTop=sqlBox.scrollLeft=0;
  hintCount=0;showHints();showSteps(q);showLeads();updateCode();showNav();
  byId("session").value=pref("session:"+q.id,"A");
  byId("save-label").textContent=dirty.has(q.id) ? "Save changes" : progress[q.id]?.sql != null ? "Draft saved" : "Save draft";
  byId("next").hidden= !progress[q.id]?.completed || quests.indexOf(q) === quests.length - 1;
  byId("loading").hidden=true;byId("quest").hidden=false;
  byId("rail").classList.remove("open");byId("browse").setAttribute("aria-expanded","false");
  const key = sessionKey(q.id,byId("session").value);
  renderRows(results.get(key));message(busy.has(key) ? "Query running…" : "");
  controls();usePane("results");loadSchema(q.id);
  if (manual) { byId("quest").focus({preventScroll:true});byId("quest").scrollIntoView({block:"start"}); }
  if (token===navigation && backup) saveDraft(q.id);
}
async function run(action) {
  const q=current, session=byId("session").value, key=sessionKey(q.id,session);
  if (busy.has(key)) return;
  const selected = sqlBox.selectionStart !== sqlBox.selectionEnd;
  const sql = (selected && action !== "submit" ? sqlBox.value.slice(sqlBox.selectionStart,sqlBox.selectionEnd) : sqlBox.value).trim();
  if (!sql) {message("Enter a SQL statement to continue.");sqlBox.focus();return;}
  const note = noteBox.value;
  if (action === "submit" && q.mode === "investigation" && note.trim().length < 20) {
    usePane("notes");message("Add your findings to the case notes before submitting this investigation.");noteBox.focus();return;
  }
  const visible = () => current.id === q.id && byId("session").value === session;
  busy.set(key,true);controls();message(action === "submit" ? "Checking your evidence…" : "Query running…");
  try {
    await saveDraft(q.id);
    const data = await api("run",{id:q.id,sql,action,note,session});
    results.set(key,data);
    if (data.plan) historyByQuest.set(q.id,[{...data,sql},...(historyByQuest.get(q.id)||[])]);
    if (data.passed) {
      progress[q.id]={...progress[q.id],completed:true};
      showNav();
      if (q.id===current.id) {
        byId("quest-state").textContent="Completed";
        byId("next").hidden=quests.indexOf(q)===quests.length-1;
      }
    }
    if (visible()) {
      renderRows(data);
      usePane(data.plan ? "plans" : "results");
      message(data.feedback || (data.plan ? "Plan captured." : "Query completed."),data.passed===true?"success":data.passed===false?"error":"");
      if (action==="run") loadSchema(q.id);
    }
  } catch(e) {
    results.set(key,{error:e.message});
    if (visible()) {renderRows(results.get(key));usePane("results");message("Statement could not complete.","error");}
  } finally {
    busy.delete(key);controls();
  }
}
function openCasebook() {
  const box = byId("journal-body");
  box.replaceChildren();
  const entries = quests.filter(q=>progress[q.id]?.completed || progress[q.id]?.sql != null || progress[q.id]?.note);
  if (!entries.length) box.append(element("p","Your saved queries, notes and completed quests will appear here."));
  entries.forEach(q=>{
    const row = element("button",null,"journal-row");
    row.append(element("span",q.title),element("small",progress[q.id]?.completed?"Completed":"In progress"));
    row.onclick=()=>{byId("journal").close();selectQuest(q,true);};
    box.append(row);
  });
  byId("journal").showModal();
}
async function exportCasebook() {
  const btn = byId("export");btn.disabled=true;
  try {
    const entries=[];
    for(const q of quests) {
      const history = await api("history?id="+encodeURIComponent(q.id));
      if (progress[q.id] || history.length) entries.push({id:q.id,title:q.title,...progress[q.id],history});
    }
    const url=URL.createObjectURL(new Blob([JSON.stringify({course:"The Night Market Ledger",exported:new Date().toISOString(),entries},null,2)],{type:"application/json"}));
    const a=element("a");a.href=url;a.download="night-market-casebook.json";document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);
  } catch(e) {byId("journal-body").prepend(element("p","Export could not finish. "+e.message));}
  finally {btn.disabled=false;}
}
async function resetLab() {
  const q = current, scale=byId("scale").value;
  byId("confirm-reset").disabled=true;
  try {
    await api("reset",{id:q.id,scale});
    storePref("scale:"+q.id,scale);
    for(const name of ["A","B"]) results.delete(sessionKey(q.id,name));
    if (q.id===current.id) {
      renderRows(null);usePane("results");loadSchema(q.id);
      message("Lab rebuilt with the "+scale+" fixture. Both sessions are ready.","success");
    }
  } catch(e){message(e.message,"error");}
  finally {byId("confirm-reset").disabled=false;byId("settings").close();}
}
async function boot() {
  try {
    [quests,progress] = await Promise.all([api("quests"),api("progress")]);
    if (!Array.isArray(quests) || !quests.length) throw new Error("The local course has no quests to open.");
    byId("connection").textContent="Local workshop";byId("connection").classList.add("connected");
    const hash = location.hash.slice(1);
    const id = hash ? decodeURIComponent(hash) : pref("quest","");
    await selectQuest(quests.find(q=>q.id===id)||quests[0]);
  } catch(e) {
    byId("connection").textContent="Offline";
    const box=byId("loading");box.hidden=false;
    const retry=element("button","Try again","small");retry.onclick=()=>{box.textContent="Opening the ledger…";boot();};
    box.replaceChildren(element("p",e.message),retry);
  }
}
const cancelButton=element("button","Cancel","small");
cancelButton.id="cancel";cancelButton.hidden=true;
byId("run").after(cancelButton);
cancelButton.onclick=async()=>{
  const q=current, session=byId("session").value;
  cancelButton.disabled=true;
  try {await api("cancel",{id:q.id,session});}
  catch(e) {if(q.id===current.id)message(e.message,"error");}
  finally{cancelButton.disabled=false;}
};
["run","explain","submit"].forEach(action=>byId(action).onclick=()=>run(action));
document.querySelectorAll("[data-pane]").forEach(b=>b.onclick=()=>usePane(b.dataset.pane));
document.querySelectorAll("[data-close]").forEach(b=>b.onclick=()=>byId(b.dataset.close).close());
sqlBox.addEventListener("input",()=>{updateCode();markDirty();});
sqlBox.addEventListener("scroll",syncScroll);
noteBox.addEventListener("input",markDirty);
sqlBox.addEventListener("keydown",e=>{
  if(e.key==="Enter"&&(e.ctrlKey||e.metaKey)){e.preventDefault();run("run");}
});
byId("more-hints").onclick=()=>{hintCount++;showHints();};
byId("save").onclick=()=>{markDirty();saveDraft(current.id,true);};
byId("casebook").onclick=()=>{if(current)openCasebook();};
byId("export").onclick=exportCasebook;
byId("reset").onclick=()=>{byId("scale").value=pref("scale:"+current.id,"small");byId("settings").showModal();};
byId("confirm-reset").onclick=resetLab;
byId("session").onchange=()=>{
  const session=byId("session").value,key=sessionKey(current.id,session);
  storePref("session:"+current.id,session);
  renderRows(results.get(key));message(busy.has(key)?"Query running…":"");controls();usePane("results");
};
byId("next").onclick=()=>selectQuest(quests[quests.indexOf(current)+1],true);
byId("browse").setAttribute("aria-controls","rail");
byId("browse").setAttribute("aria-expanded","false");
byId("browse").onclick=()=>{
  const opened=byId("rail").classList.toggle("open");
  byId("browse").setAttribute("aria-expanded",String(opened));
  if(opened) byId("close-rail").focus();
};
byId("close-rail").onclick=()=>{byId("rail").classList.remove("open");byId("browse").setAttribute("aria-expanded","false");byId("browse").focus();};
document.addEventListener("keydown",e=>{if(e.key==="Escape"&&byId("rail").classList.contains("open"))byId("close-rail").click();});
window.addEventListener("hashchange",()=>{const q=quests.find(item=>"#"+encodeURIComponent(item.id)===location.hash);if(q)selectQuest(q,true);});
boot();
