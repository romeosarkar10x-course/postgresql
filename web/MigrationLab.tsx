import { useCallback, useEffect, useRef, useState } from "react";
import type { z } from "zod";
import { labResponse, request, store, type labAction, type Quest } from "./api";
import type { Course } from "./course";

type Evidence = NonNullable<z.infer<typeof labResponse>["evidence"]>;

function EvidenceReport({ report }: { report: Evidence }) {
    function download() {
        const blob = new Blob([JSON.stringify(report, null, 2) + "\n"], { type: "application/json" });
        const link = document.createElement("a");
        link.href = URL.createObjectURL(blob);
        link.download = "migrate-shop-" + report.attempt + ".json";
        link.click();
        setTimeout(() => URL.revokeObjectURL(link.href), 1000);
    }
    return (
        <div className="toolbar">
            <span>
                {report.retest ? "Retest" : "Guided"} · {report.verified ? "Verified" : "Unverified"} ·{" "}
                {(report.downtimeMs / 1000).toFixed(1)} s simulated downtime ·{" "}
                {report.cleanedUp ? "Cleaned up" : "Stop the lab to record cleanup"}
            </span>
            <button type="button" className="small" onClick={download}>
                Download evidence
            </button>
        </div>
    );
}

type Action = z.infer<typeof labAction>;
export function MigrationLab({ course, q }: { course: Course; q: Quest }) {
    const [state, setState] = useState<z.infer<typeof labResponse>>();
    const [busy, setBusy] = useState<Action>();
    const [error, setError] = useState("");
    const [retestCommand, setRetestCommand] = useState("");
    const attempt = useRef<string | undefined>(undefined);
    const [log, setLog] = useState("");
    const consoleView = useRef<HTMLPreElement>(null);
    const pending = useRef(false);
    const revision = useRef(0);
    const draft = course.draft(q);
    const running = state?.running;
    const retest = running && state?.retest;
    const checking = !state && !error;
    const commandText = checking ? "" : retest ? retestCommand : draft.sql;
    const perform = useCallback(
        async (action: Action, command?: string) => {
            if (pending.current) return;
            if (
                (action === "reset" || action === "stop" || action === "retest") &&
                !window.confirm(
                    action === "stop"
                        ? "Remove both lab databases and the dump file? You can download the final report after cleanup."
                        : "Replace the lab and its evidence? Download any report you want to keep first. Saved progress and notes will remain.",
                )
            )
                return;
            const current = ++revision.current;
            if (action !== "status") {
                pending.current = true;
                setBusy(action);
            }
            if (action === "verify") await course.save(q.id);
            const result = await request("lab/" + action, labResponse, { id: q.id, command });
            if (current !== revision.current) return;
            pending.current = false;
            setBusy(undefined);
            if (result.isErr()) {
                setError(result.error);
                setState(undefined);
                return;
            }
            const data = result.value;
            if (data.evidence?.attempt !== attempt.current) {
                attempt.current = data.evidence?.attempt;
                setRetestCommand("");
                setLog("");
            }
            setState(data);
            setError(data.error ?? "");
            if (action === "status") return;
            if (action === "reset" && data.running && !data.error) course.edit(q, { sql: q.starter, assisted: false });
            const message = data.error ?? data.output ?? (data.running ? "Ready." : "Stopped.");
            setLog((previous) =>
                (
                    (action === "reset" || action === "start" || action === "retest" ? "" : previous) +
                    "$ " +
                    (command ?? action) +
                    "\n" +
                    message +
                    "\n"
                ).slice(-24000),
            );
            if (action === "verify" && data.running && data.passed && !data.error) {
                course.progress[q.id] = {
                    ...course.draft(q),
                    completed: true,
                    assistedSolve: data.retest ? false : course.draft(q).assisted,
                };
                course.refresh();
            }
        },
        [course, q],
    );
    useEffect(() => {
        store("quest", q.id);
        void perform("status");
        const timer = setInterval(() => {
            if (!document.hidden) void perform("status");
        }, 15000);
        return () => {
            clearInterval(timer);
            void course.save(q.id);
        };
    }, [course, q, perform]);
    useEffect(() => {
        const el = consoleView.current;
        if (el) el.scrollTop = el.scrollHeight;
    }, [log]);
    const done = course.progress[q.id]?.completed;
    return (
        <section className="quest" id="quest" tabIndex={-1}>
            <div className="route">
                {q.track} / {q.act}
            </div>
            <div className="quest-heading">
                <h2 id="quest-title">{q.title}</h2>
                <span id="quest-state">{done && "Completed"}</span>
            </div>
            <p className="skill">
                {q.skill} · {retest ? "Independent retest" : q.difficulty} · Docker
            </p>
            <div className="desk">
                <article className="brief">
                    <div className="panel-heading">
                        <h3>Migration brief</h3>
                    </div>
                    <p id="scene">{q.scene}</p>
                    <p id="task">{q.task}</p>
                    {retest ? (
                        <p>
                            New orders have arrived. Discover the new counts and totals yourself. Use a custom archive
                            named shop.dump. The walkthrough and saved drafts are hidden during the retest.
                        </p>
                    ) : (
                        state && (
                            <>
                                {q.lesson.map((line) => (
                                    <p key={line}>{line}</p>
                                ))}
                                <details className="fold">
                                    <summary>Command reference</summary>
                                    <p>
                                        Use psql -h source or -h destination with -d shop -c and one quoted inspection
                                        command. The lab supplies the credentials.
                                    </p>
                                    <pre>{String.raw`\dt
\di
\d orders
SELECT version()
SELECT count(*) FROM orders
SELECT * FROM orders ORDER BY id
SELECT sum(total) FROM orders`}</pre>
                                    <p>{q.hints[0]}</p>
                                </details>
                                <details
                                    className="fold"
                                    onToggle={(e) => {
                                        if (e.currentTarget.open) course.edit(q, { assisted: true });
                                    }}
                                >
                                    <summary>Worked migration</summary>
                                    <p>
                                        Choose a command to load it into the console. Run them in order on a fresh lab.
                                    </p>
                                    {q.solution.split("\n").map((cmd) => (
                                        <button
                                            key={cmd}
                                            className="small lab-example"
                                            onClick={() => course.edit(q, { sql: cmd, assisted: true })}
                                        >
                                            {cmd}
                                        </button>
                                    ))}
                                </details>
                            </>
                        )
                    )}
                    {done && <p>{q.review}</p>}
                    {done && state && (
                        <>
                            <p>
                                Repeat the migration with different data and no walkthrough. Download your current
                                evidence before starting.
                            </p>
                            <button className="small" disabled={!!busy} onClick={() => perform("retest")}>
                                Start independent retest
                            </button>
                        </>
                    )}
                </article>
                <div className="lab-console">
                    <div className="toolbar">
                        <strong role="status">
                            {busy
                                ? "Working · " + busy
                                : running
                                  ? "Running"
                                  : state
                                    ? "Stopped"
                                    : error
                                      ? "Unavailable"
                                      : "Checking…"}
                        </strong>
                        {running && state?.idleSeconds !== undefined && (
                            <span>Idle cleanup in {Math.ceil(state.idleSeconds / 60)} min</span>
                        )}
                        {!state && (
                            <button className="small" disabled={!!busy} onClick={() => perform("status")}>
                                Refresh status
                            </button>
                        )}
                        {state && !running && (
                            <button className="primary" disabled={!!busy} onClick={() => perform("start")}>
                                Start lab
                            </button>
                        )}
                        {running && (
                            <>
                                <button className="small" disabled={!!busy} onClick={() => perform("reset")}>
                                    {retest ? "Return to guided lab" : "Reset lab"}
                                </button>
                                <button className="small" disabled={!!busy} onClick={() => perform("stop")}>
                                    Stop lab
                                </button>
                            </>
                        )}
                    </div>
                    {state?.evidence && <EvidenceReport report={state.evidence} />}
                    {error && <p role="alert">{error}</p>}
                    {!state && error && (
                        <div>
                            <p>
                                On a trusted Docker host, enable the dedicated manager from the course directory. It
                                receives host Docker access.
                            </p>
                            <pre>
                                docker pull postgres:18{"\n"}docker compose -f compose.yaml -f compose.labs.yaml up -d
                                --build
                            </pre>
                        </div>
                    )}
                    <p>
                        <strong>source</strong> · PostgreSQL 17 → <strong>destination</strong> · PostgreSQL 18
                    </p>
                    <pre className="lab-output" ref={consoleView} role="log" tabIndex={0}>
                        {log ||
                            (running
                                ? "Connected to the running lab. The archive and databases are still available."
                                : "Start the lab to inspect the shop database.")}
                    </pre>
                    <form
                        onSubmit={(e) => {
                            e.preventDefault();
                            if (running && commandText.trim()) void perform("command", commandText);
                        }}
                    >
                        <label>
                            Client command
                            <textarea
                                rows={3}
                                disabled={checking}
                                maxLength={2048}
                                spellCheck={false}
                                value={commandText}
                                onChange={(e) =>
                                    retest ? setRetestCommand(e.target.value) : course.edit(q, { sql: e.target.value })
                                }
                                onKeyDown={(e) => {
                                    if (e.key === "Enter" && !e.shiftKey) {
                                        e.preventDefault();
                                        e.currentTarget.form?.requestSubmit();
                                    }
                                }}
                            />
                        </label>
                        <div className="toolbar">
                            <button className="primary" disabled={!running || !!busy || !commandText.trim()}>
                                Run command
                            </button>
                            <button
                                type="button"
                                className="small"
                                disabled={!running || !!busy}
                                onClick={() => perform("verify")}
                            >
                                Verify migration
                            </button>
                        </div>
                    </form>
                    <p>
                        Run one supported psql, pg_dump or pg_restore command at a time. Stop, reset and idle cleanup
                        erase lab data. Commands and verification refresh the timer.
                    </p>
                    {!checking && !retest && (
                        <label>
                            Migration notes
                            <textarea
                                rows={3}
                                maxLength={20000}
                                value={draft.note}
                                onChange={(e) => course.edit(q, { note: e.target.value })}
                            />
                        </label>
                    )}
                    {course.messages.get(q.id) && <p role="alert">{course.messages.get(q.id)}</p>}
                </div>
            </div>
        </section>
    );
}
