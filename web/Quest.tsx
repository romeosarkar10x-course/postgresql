import { AttemptPanel } from "./Attempt";
import type { Attempt, Submission } from "../shared/attempt";
import { ExerciseForm } from "./ExerciseForm";
import { useEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { Icon } from "./Icon";
import { Course } from "./course";
import { request, preference, store, sessionSchema, scaleSchema, okSchema } from "./api";
import type { Quest, Session } from "./api";
import { SessionView } from "./SessionView";
import { History } from "./Panels";

const panes = ["SQL", "Plans", "Runs", "Notes"] as const;
type Pane = (typeof panes)[number];
export function QuestView({ course, q }: { course: Course; q: Quest }) {
    const [attempt, setAttempt] = useState<Attempt>();
    function submitted(sql: string, passed: boolean | undefined, reasoning?: string) {
        if (!attempt) return;
        const result: Submission = {
            sql,
            ...(reasoning !== undefined && { reasoning }),
            at: new Date().toISOString(),
            outcome: passed === undefined ? "unknown" : passed ? "passed" : "failed",
        };
        setAttempt((a) =>
            a && a.startedAt === attempt.startedAt ? { ...a, submissions: [...a.submissions, result] } : a,
        );
    }
    function markAssistance() {
        course.edit(q, { assisted: true });
        setAttempt((a) => a && { ...a, assistanceSeen: true });
    }
    const [pane, setPane] = useState<Pane>("SQL");
    const [hints, setHints] = useState(0);
    const [session, setSession] = useState(() => preference("session:" + q.id, sessionSchema, "A"));
    const [scale, setScale] = useState(() => preference("scale:" + q.id, scaleSchema, "small"));
    const [resetting, setResetting] = useState(false);
    const [historyVersion, setHistoryVersion] = useState(0);
    const [revision, setRevision] = useState(0);
    const [step, setStep] = useState<{ session: Session; sql: string }>();
    const settings = useRef<HTMLDialogElement>(null);

    const pathNext = course.quests.find((item) => item.prerequisites.includes(q.id));
    const activeSession = useRef(session);
    useEffect(() => {
        store("quest", q.id);
        void course.save(q.id);
        return () => {
            void course.save(q.id);
        };
    }, [course, q]);
    const concept = q.mode === "decision" || q.mode === "matching";
    const standalone = concept || q.mode === "program";
    const draft = course.draft(q);
    const key = q.id + ":" + session;

    const done = course.progress[q.id]?.completed;
    const next = pathNext ?? course.quests[course.quests.indexOf(q) + 1];
    function message(text: string) {
        course.messages.set(key, text);
        course.refresh();
    }
    function changeSession(value: Session) {
        activeSession.current = value;
        setSession(value);
        store("session:" + q.id, value);
        setPane("SQL");
    }
    async function reset() {
        setResetting(true);
        const r = await request("reset", okSchema, { id: q.id, scale });
        if (r.isOk()) {
            store("scale:" + q.id, scale);
            const rebuild = { at: new Date().toISOString(), scale };
            setAttempt((a) => a && { ...a, rebuilds: [...a.rebuilds, rebuild] });
            setStep(undefined);
            setRevision((v) => v + 1);
            setPane("SQL");
            message("Lab rebuilt with the " + scale + " fixture. Both sessions are ready.");
        } else message(r.error);
        settings.current?.close();
        setResetting(false);
    }
    return (
        <section className="quest" id="quest" tabIndex={-1}>
            <div className="route">
                <span>{q.track}</span>
                <span aria-hidden="true">/</span>
                <span>{q.act}</span>
            </div>
            <div className="quest-heading">
                <h2 id="quest-title">{q.title}</h2>
                <span id="quest-state">{done && "Completed"}</span>
            </div>
            <p className="skill">
                {q.skill} · {q.difficulty} · {!standalone && q.dataset + " · "}
                {q.mode}
            </p>
            {(q.prerequisites.length > 0 || pathNext) && (
                <nav className="practice-path" aria-label="Practice path">
                    {q.prerequisites.map((id) => (
                        <Link key={id} to={"/" + id}>
                            Suggested first · {course.quests.find((x) => x.id === id)?.title}
                        </Link>
                    ))}
                    {pathNext && (
                        <Link to={"/" + pathNext.id}>
                            Next · {pathNext.difficulty} · {pathNext.title}
                        </Link>
                    )}
                </nav>
            )}
            <div className="desk">
                <article className="brief">
                    <div className="panel-heading">
                        <Icon name="scroll" />
                        <h3>Quest brief</h3>
                    </div>
                    {q.mode === "investigation" && (
                        <details className="fold">
                            <summary>How this is assessed</summary>
                            <p>
                                Automatic checks cover recorded statements and any specified session, error and
                                observation checkpoints. Complete the question in Notes and explain the outcome. For
                                self-review, compare your prediction with a measured result, explain why it changed and
                                describe a test that could disprove your explanation. The grader cannot evaluate that
                                reasoning.
                            </p>
                        </details>
                    )}
                    <p id="scene">{q.scene}</p>
                    {!!q.leads.length && (
                        <div id="leads">
                            <label>Choose your lead</label>
                            <div className="lead-controls">
                                {q.leads.map((l) => (
                                    <button
                                        key={l.title}
                                        className="small"
                                        aria-pressed={draft.lead === l.title}
                                        onClick={() => {
                                            course.edit(q, { lead: l.title });
                                            setStep({ session, sql: l.starter });
                                            setPane("SQL");
                                        }}
                                    >
                                        {l.title}
                                    </button>
                                ))}
                            </div>
                            <p>{q.leads.find((l) => l.title === draft.lead)?.instruction}</p>
                        </div>
                    )}
                    <h4>Your objective</h4>
                    {q.mode === "change" && (
                        <p>Submit the entire SQL tab against a fresh stockroom. Run all changes only your own lab.</p>
                    )}
                    <p id="task">{q.task}</p>
                    {q.conclusion && (
                        <button className="small" onClick={() => setPane("Notes")}>
                            {draft.conclusion ? "Review conclusion in Notes" : "Answer the question in Notes"}
                        </button>
                    )}
                    <AttemptPanel q={q} attempt={attempt} setAttempt={setAttempt} assisted={!!draft.assisted} />
                    {q.setup && (
                        <details className="fold">
                            <summary>Starting schema and data</summary>
                            <pre>{q.setup}</pre>
                        </details>
                    )}
                    <details
                        className="fold"
                        onToggle={(e) => {
                            if (concept && e.currentTarget.open) markAssistance();
                        }}
                    >
                        <summary>Field guide</summary>
                        <div id="lesson">
                            {q.lesson.map((t) => (
                                <p key={t}>{t}</p>
                            ))}
                        </div>
                    </details>
                    {!!q.walkthrough.length && (
                        <details className="fold">
                            <summary>Guided lab steps</summary>
                            <ol>
                                {q.walkthrough.map((s, i) => (
                                    <li key={i}>
                                        <p>
                                            Session {s.session} · {s.action === "explain" ? "Explain" : "Run SQL"}
                                            {s.scale && " · Use the " + s.scale + " fixture"}
                                            {s.expectedError && " · An error is expected"}
                                        </p>
                                        <pre>{s.sql}</pre>
                                        <button
                                            className="small"
                                            onClick={() => {
                                                changeSession(s.session);
                                                setStep({ session: s.session, sql: s.sql });
                                            }}
                                        >
                                            Load step in editor
                                        </button>
                                    </li>
                                ))}
                            </ol>
                        </details>
                    )}
                    {(!standalone || q.mode === "program") && (
                        <>
                            {" "}
                            <details className="fold">
                                <summary>Hints</summary>
                                <ol>
                                    {q.hints.slice(0, hints).map((t) => (
                                        <li key={t}>{t}</li>
                                    ))}
                                </ol>
                                {hints < q.hints.length && (
                                    <button
                                        className="small"
                                        onClick={() => {
                                            markAssistance();
                                            setHints(hints + 1);
                                        }}
                                    >
                                        {hints ? "Reveal next hint" : "Reveal a hint"}
                                    </button>
                                )}
                            </details>
                            <details
                                className="fold"
                                onToggle={(e) => {
                                    if (e.currentTarget.open) markAssistance();
                                }}
                            >
                                <summary>Worked solution</summary>
                                <pre>{q.solution}</pre>
                                {q.conclusion && <p>{q.conclusion.choices[q.conclusion.answer]}</p>}
                                <p id="review">{q.review}</p>
                            </details>
                            {!standalone && (
                                <button
                                    className="small"
                                    onClick={() => {
                                        setHints(0);
                                        course.edit(q, {
                                            assisted: false,
                                            sql: "",
                                            ...(q.conclusion && { conclusion: "" }),
                                        });
                                        setStep({ session, sql: "" });
                                        setPane("SQL");
                                        document
                                            .querySelectorAll<HTMLDetailsElement>(".brief details")
                                            .forEach((el) => (el.open = false));
                                    }}
                                >
                                    Retry from blank
                                </button>
                            )}
                        </>
                    )}
                </article>
                {standalone ? (
                    <ExerciseForm
                        onSubmit={submitted}
                        course={course}
                        q={q}
                        onRetry={() => {
                            setHints(0);
                            if (concept) {
                                const at = new Date().toISOString();
                                setAttempt((a) => a && { ...a, retries: [...(a.retries ?? []), at] });
                            }
                        }}
                    />
                ) : (
                    <section className="workbench" aria-label="SQL workbench">
                        <div className="panel-heading bench-heading">
                            <Icon name="terminal" />
                            <h3>SQL workbench</h3>
                            <label className="session-label">
                                <span className="sr">Database session</span>
                                <select
                                    value={session}
                                    onChange={(e) => changeSession(sessionSchema.parse(e.target.value))}
                                >
                                    {sessionSchema.options.map((s) => (
                                        <option key={s} value={s}>
                                            Session {s}
                                        </option>
                                    ))}
                                </select>
                            </label>
                        </div>
                        {sessionSchema.options.map((label) => (
                            <div key={label + revision} hidden={label !== session}>
                                <SessionView
                                    course={course}
                                    q={q}
                                    session={label}
                                    active={label === session}
                                    step={step?.session === label ? step : undefined}
                                    onSubmit={submitted}
                                    onRun={() => setHistoryVersion((v) => v + 1)}
                                    onPlan={() => {
                                        if (activeSession.current === label) setPane("Plans");
                                    }}
                                />
                            </div>
                        ))}
                        <div className="run-status" role="status">
                            {course.messages.get(q.id) || course.messages.get(key)}
                        </div>
                        <div className="tabs" aria-label="Workbench panels">
                            {panes.map((p) => (
                                <button key={p} aria-pressed={pane === p} onClick={() => setPane(p)}>
                                    {p}
                                </button>
                            ))}
                        </div>
                        <div hidden={pane === "SQL"} className="pane" id={"pane-" + pane.toLowerCase()}>
                            {(pane === "Plans" || pane === "Runs") && (
                                <History
                                    key={pane + revision + "-" + historyVersion}
                                    id={q.id}
                                    plans={pane === "Plans"}
                                />
                            )}
                            {pane === "Notes" && (
                                <>
                                    {q.conclusion && (
                                        <div className="decision">
                                            <fieldset>
                                                <legend>{q.conclusion.question}</legend>
                                                {q.conclusion.choices.map((choice) => (
                                                    <label key={choice}>
                                                        <input
                                                            type="radio"
                                                            name="conclusion"
                                                            value={choice}
                                                            checked={draft.conclusion === choice}
                                                            onChange={() => course.edit(q, { conclusion: choice })}
                                                        />
                                                        {choice}
                                                    </label>
                                                ))}
                                            </fieldset>
                                        </div>
                                    )}
                                    <label htmlFor="note">Case notes</label>
                                    <p className="muted">
                                        Record your prediction, what you measured, and what changed.
                                    </p>
                                    <textarea
                                        id="note"
                                        autoFocus={!q.conclusion}
                                        rows={5}
                                        placeholder="My prediction…"
                                        value={draft.note}
                                        onChange={(e) => course.edit(q, { note: e.target.value })}
                                    />
                                </>
                            )}
                        </div>
                        <div className="bench-foot">
                            <button className="text-button" onClick={() => settings.current?.showModal()}>
                                <Icon name="reset" />
                                Lab settings
                            </button>
                            <button
                                className="text-button"
                                onClick={() => {
                                    course.edit(q, {});
                                    void course.save(q.id);
                                }}
                            >
                                <Icon name="save" />
                                {course.dirty.has(q.id)
                                    ? "Save changes"
                                    : course.progress[q.id]
                                      ? "Draft saved"
                                      : "Save draft"}
                            </button>
                        </div>
                    </section>
                )}
            </div>
            {done && next && (
                <Link className="small next" to={"/" + next.id}>
                    Next quest
                </Link>
            )}
            <dialog ref={settings}>
                <div className="dialog-head">
                    <h2>Lab settings</h2>
                    <button className="small" onClick={() => settings.current?.close()}>
                        Close
                    </button>
                </div>
                <p>
                    Rebuild this quest’s database to replay the case. This discards its table changes and closes both
                    sessions. Your saved work and progress stay in the casebook.
                </p>
                <label htmlFor="scale">Fixture size</label>
                <select id="scale" value={scale} onChange={(e) => setScale(scaleSchema.parse(e.target.value))}>
                    <option value="small">Small · hand-checkable data</option>
                    <option value="large">Large · performance practice</option>
                </select>
                <div className="dialog-foot">
                    <button className="primary" disabled={resetting} onClick={reset}>
                        Rebuild lab
                    </button>
                </div>
            </dialog>
        </section>
    );
}
