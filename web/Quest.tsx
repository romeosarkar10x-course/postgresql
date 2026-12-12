import { useEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { Icon } from "./Icon";
import { Course } from "./course";
import { request, preference, store, sessionSchema, scaleSchema, okSchema } from "./api";
import type { Action, Quest, Session } from "./api";
import { Editor } from "./Editor";
import { Results, Schema, History } from "./Panels";

const panes = ["Results","Schema","Plans","Runs","Notes"] as const;
type Pane = typeof panes[number];
export function QuestView({course,q}: {course:Course,q:Quest}) {
  const [pane,setPane] = useState<Pane>("Results");
  const [hints,setHints] = useState(0);
  const [session,setSession] = useState(()=>preference("session:"+q.id,sessionSchema,"A"));
  const [scale,setScale] = useState(()=>preference("scale:"+q.id,scaleSchema,"small"));
  const [resetting,setResetting] = useState(false);
  const [canceling,setCanceling] = useState(false);
  const [revision,setRevision] = useState(0);
  const editor = useRef<HTMLTextAreaElement>(null);
  const settings = useRef<HTMLDialogElement>(null);
  const mounted = useRef(true);
  const activeSession = useRef(session);
  useEffect(()=>{
    mounted.current=true;
    store("quest",q.id);
    void course.save(q.id);
    return ()=>{mounted.current=false;void course.save(q.id);};
  },[course,q]);
  const draft = course.draft(q);
  const key = q.id+":"+session;
  const busy = course.busy.has(key);
  const done = course.progress[q.id]?.completed;
  const next = course.quests[course.quests.indexOf(q)+1];
  function message(text:string) {course.messages.set(key,text);course.refresh();}
  function changeSession(value:Session) {
    activeSession.current=value;setSession(value);store("session:"+q.id,value);setPane("Results");
  }
  async function run(action:Action) {
    const input = editor.current;
    const sql = (input && action !== "submit" && input.selectionStart !== input.selectionEnd ?
      draft.sql.slice(input.selectionStart,input.selectionEnd) : draft.sql).trim();
    if (!sql) {message("Enter a SQL statement to continue.");input?.focus();return;}
    if (action==="submit" && q.mode==="investigation" && draft.note.trim().length<20) {
      setPane("Notes");message("Add your findings to the case notes before submitting this investigation.");return;
    }
    const r = await course.run(q,session,sql,action);
    if (mounted.current && activeSession.current===session && r) {
      setPane(r.isOk() && r.value.plan ? "Plans" : "Results");setRevision(v=>v+1);
    }
  }
  async function cancel() {
    setCanceling(true);
    const r = await request("cancel",okSchema,{id:q.id,session});
    if(r.isErr())message(r.error);
    setCanceling(false);
  }
  async function reset() {
    setResetting(true);
    const r = await request("reset",okSchema,{id:q.id,scale});
    if (r.isOk()) {
      store("scale:"+q.id,scale);
      for (const s of sessionSchema.options) course.results.delete(q.id+":"+s);
      setPane("Results");message("Lab rebuilt with the "+scale+" fixture. Both sessions are ready.");
    } else message(r.error);
    settings.current?.close();setResetting(false);
  }
  return <section className="quest" id="quest" tabIndex={-1}>
    <div className="route"><span>{q.track}</span><span aria-hidden="true">/</span><span>{q.act}</span></div>
    <div className="quest-heading"><h2 id="quest-title">{q.title}</h2><span id="quest-state">{done && "Completed"}</span></div>
    <p className="skill">{q.skill}</p><div className="desk"><article className="brief">
      <div className="panel-heading"><Icon name="scroll"/><h3>Quest brief</h3></div><p id="scene">{q.scene}</p>
      {!!q.leads.length && <div id="leads"><label>Choose your lead</label><div className="lead-controls">{q.leads.map(l=><button key={l.title} className="small" aria-pressed={draft.lead===l.title} onClick={()=>{
        const untouched=!draft.sql.trim() || draft.sql===q.starter || q.leads.some(o=>o.starter===draft.sql);
        course.edit(q,{lead:l.title,sql:untouched ? l.starter : draft.sql});
      }}>{l.title}</button>)}</div><p>{q.leads.find(l=>l.title===draft.lead)?.instruction}</p></div>}
      <h4>Your objective</h4><p id="task">{q.task}</p>
      <details className="fold"><summary>Field guide</summary><div id="lesson">{q.lesson.map(t=><p key={t}>{t}</p>)}</div></details>
      {!!q.walkthrough.length && <details className="fold"><summary>Guided lab steps</summary><ol>{q.walkthrough.map((s,i)=><li key={i}><p>Session {s.session} · {s.action==="explain"?"Explain":"Run SQL"}{s.scale && " · Use the "+s.scale+" fixture"}{s.expectedError && " · An error is expected"}</p><pre>{s.sql}</pre><button className="small" onClick={()=>{
        if(draft.sql.trim() && draft.sql!==q.starter && !q.walkthrough.some(step=>step.sql===draft.sql) && !confirm("Replace your current editor SQL with this lab step?"))return;
        changeSession(s.session);course.edit(q,{sql:s.sql});editor.current?.focus();
      }}>Load step in editor</button></li>)}</ol></details>}
      <details className="fold"><summary>Hints</summary><ol>{q.hints.slice(0,hints).map(t=><li key={t}>{t}</li>)}</ol>{hints<q.hints.length && <button className="small" onClick={()=>setHints(hints+1)}>{hints?"Reveal next hint":"Reveal a hint"}</button>}</details>
      <details className="fold"><summary>Worked solution</summary><pre>{q.solution}</pre><p id="review">{q.review}</p></details>
    </article><section className="workbench" aria-label="SQL workbench">
      <div className="panel-heading bench-heading"><Icon name="terminal"/><h3>SQL workbench</h3><label className="session-label"><span className="sr">Database session</span><select value={session} onChange={e=>changeSession(sessionSchema.parse(e.target.value))}>{sessionSchema.options.map(s=><option key={s} value={s}>Session {s}</option>)}</select></label></div>
      <Editor sql={draft.sql} edit={sql=>course.edit(q,{sql})} editor={editor} run={()=>void run("run")}/>
      <div className="toolbar"><button className="primary" disabled={busy} title="Run SQL (Ctrl or Command + Enter)" onClick={()=>void run("run")}><Icon name="play"/>Run SQL</button>
        {busy && <button className="small" disabled={canceling} onClick={cancel}>Cancel</button>}
        <button className="small" disabled={busy} onClick={()=>void run("explain")}>Explain</button><button className="small submit" disabled={busy} onClick={()=>void run("submit")}><Icon name="check"/>Submit</button></div>
      <div className="run-status" role="status">{course.messages.get(q.id) || course.messages.get(key)}</div>
      <div className="tabs" aria-label="Workbench panels">{panes.map(p=><button key={p} aria-pressed={pane===p} onClick={()=>setPane(p)}>{p}</button>)}</div>
      <div className="pane" id={"pane-"+pane.toLowerCase()}>{pane==="Results" && <Results result={course.results.get(key)}/>}
        {pane==="Schema" && <Schema id={q.id}/>}
        {(pane==="Plans" || pane==="Runs") && <History key={pane+revision} id={q.id} plans={pane==="Plans"}/>}
        {pane==="Notes" && <><label htmlFor="note">Case notes</label><p className="muted">Record your prediction, what you measured, and what changed.</p><textarea id="note" autoFocus rows={5} placeholder="My prediction…" value={draft.note} onChange={e=>course.edit(q,{note:e.target.value})}/></>}</div>
      <div className="bench-foot"><button className="text-button" onClick={()=>settings.current?.showModal()}><Icon name="reset"/>Lab settings</button><button className="text-button" onClick={()=>{course.edit(q,{});void course.save(q.id);}}><Icon name="save"/>{course.dirty.has(q.id)?"Save changes":course.progress[q.id]?"Draft saved":"Save draft"}</button></div>
    </section></div>
    {done && next && <Link className="small next" to={"/"+next.id}>Next quest</Link>}
    <dialog ref={settings}><div className="dialog-head"><h2>Lab settings</h2><button className="small" onClick={()=>settings.current?.close()}>Close</button></div>
      <p>Rebuild this quest’s database to replay the case. This discards its table changes and closes both sessions. Your saved work and progress stay in the casebook.</p>
      <label htmlFor="scale">Fixture size</label><select id="scale" value={scale} onChange={e=>setScale(scaleSchema.parse(e.target.value))}><option value="small">Small · hand-checkable data</option><option value="large">Large · performance practice</option></select>
      <div className="dialog-foot"><button className="primary" disabled={resetting} onClick={reset}>Rebuild lab</button></div></dialog>
  </section>;
}
