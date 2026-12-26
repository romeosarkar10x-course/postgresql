import { useCallback, useEffect, useRef, useState } from "react";
import type { z } from "zod";
import { labResponse, request, store, type labAction, type Quest } from "./api";
import { useSearchParams } from "react-router-dom";
import { isRehearsal, rehearsals } from "../shared/rehearsals";
import type { Course } from "./course";

type Evidence = NonNullable<z.infer<typeof labResponse>["evidence"]>;

function download(report: Evidence | NonNullable<z.infer<typeof labResponse>["rehearsal"]>) {
    const blob = new Blob([JSON.stringify(report, null, 2) + "\n"], { type: "application/json" });
    const link = document.createElement("a");
    link.href = URL.createObjectURL(blob);
    link.download = ("template" in report ? report.template : "migrate-shop") + "-" + report.attempt + ".json";
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}
function EvidenceReport({ report }: { report: Evidence }) {
    return (
        <div className="toolbar">
            <span>
                {report.retest ? "Retest" : "Guided"} · {report.verified ? "Verified" : "Unverified"} ·{" "}
                {(report.downtimeMs / 1000).toFixed(1)} s simulated downtime ·{" "}
                {report.cleanedUp ? "Cleaned up" : "Stop the lab to record cleanup"}
            </span>
            <button type="button" className="small" onClick={() => download(report)}>
                Download evidence
            </button>
        </div>
    );
}

type Action = z.infer<typeof labAction>;
export function MigrationLab({ course, q }: { course: Course; q: Quest }) {
    const [params, setParams] = useSearchParams();
    const selected = params.get("lab");
    const template = isRehearsal(selected) ? selected : undefined;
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
        async (action: Action, command?: string, run?: { template: string; retest: boolean }) => {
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
            const result = await request("lab/" + action, labResponse, { id: q.id, command, ...run });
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
            if (action === "status" || action === "rehearse") return;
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
    const setup = !state && error && (
        <div>
            <p>
                On a trusted Docker host, enable the dedicated manager from the course directory. It receives host
                Docker access.
            </p>
            <pre>
                docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh 17.12)"{"\n"}docker pull --platform
                linux/amd64 "$(sh manual/postgres-image.sh 18.7)"{"\n"}docker compose -f compose.yaml -f
                compose.labs.yaml up -d --build
            </pre>
        </div>
    );
    const picker = (
        <label className="toolbar">
            Browser lab
            <select
                style={{ maxWidth: "100%" }}
                disabled={!!busy}
                value={template ?? ""}
                onChange={(e) => {
                    setParams(e.target.value ? { lab: e.target.value } : {});
                    if (state) setError("");
                }}
            >
                <option value="">Offline migration · migrate-shop</option>
                {Object.entries(rehearsals).map(([id, item]) => (
                    <option key={id} value={id}>
                        {item.title}
                    </option>
                ))}
            </select>
        </label>
    );
    if (template) {
        const item = rehearsals[template];
        const latest = state?.rehearsal;
        const evidence = latest?.template === template ? latest : undefined;
        function run(retest: boolean) {
            if (
                !template ||
                (latest &&
                    !window.confirm("Replace the latest rehearsal report? Download it first if you want to keep it."))
            )
                return;
            void perform("rehearse", undefined, { template, retest });
        }
        return (
            <section className="quest" id="quest" tabIndex={-1}>
                {picker}
                <div className="quest-heading">
                    <h2 id="quest-title">{item.title}</h2>
                </div>
                <div className="desk">
                    <article className="brief">
                        <h3>Incident</h3>
                        <p id="scene">{item.scenario}</p>
                        <h4>Predict before running</h4>
                        <p id="task">{item.prediction}</p>
                        {evidence && !evidence.retest && (
                            <>
                                <h4>Expected invariant</h4>
                                <p>{item.invariant}</p>
                                <p>{item.guide}</p>
                            </>
                        )}
                        {template === "compare" && (
                            <p>
                                Build the comparison image once on the Docker host with{" "}
                                <code>
                                    docker build --network none -t ledger-compare:17-18 - &lt;
                                    fieldwork/compare.Dockerfile
                                </code>
                            </p>
                        )}
                    </article>
                    <div className="lab-console">
                        <p>
                            Save your prediction in the fieldwork journal. Each run executes a fixed script, checks the
                            result and removes its containers. Review the output and save your evidence before switching
                            drills.
                        </p>
                        {running && <p>Select Offline migration and stop the active shop lab first.</p>}
                        {error && <p role="alert">{error}</p>}
                        {setup}
                        <div className="toolbar">
                            <button
                                className="primary"
                                disabled={!state || running || !!busy}
                                onClick={() => run(false)}
                            >
                                Run guided rehearsal
                            </button>
                            <button className="small" disabled={!state || running || !!busy} onClick={() => run(true)}>
                                Repeat on changed data
                            </button>
                            {!state && error && (
                                <button className="small" disabled={!!busy} onClick={() => perform("status")}>
                                    Refresh status
                                </button>
                            )}
                        </div>
                        <p role="status">
                            {busy
                                ? "Running rehearsal…"
                                : evidence
                                  ? [
                                        evidence.retest ? "Changed data" : "Guided",
                                        evidence.rows + " initial rows",
                                        evidence.verified ? "Verified" : "Unverified",
                                        evidence.cleanedUp ? "Cleaned up" : "Cleanup pending",
                                    ].join(" · ")
                                  : "No run yet"}
                        </p>
                        {evidence && (
                            <pre className="lab-output" role="log" tabIndex={0}>
                                {evidence.command + "\n" + evidence.output}
                            </pre>
                        )}
                        {latest && (
                            <button className="small" disabled={!!busy} onClick={() => download(latest)}>
                                Download {latest.template} evidence
                            </button>
                        )}
                        <p>
                            Explain which observations support your decision. Repeat independently in the terminal
                            before marking your checklist. Automated runs do not change course progress.
                        </p>
                    </div>
                </div>
            </section>
        );
    }
    const done = course.progress[q.id]?.completed;
    return (
        <section className="quest" id="quest" tabIndex={-1}>
            {picker}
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
                    <p>
                        Before copying, record your prediction in the fieldwork journal. What could still fail at
                        checkout if the order counts match?
                    </p>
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
                    {done && !retest && <p>{q.review}</p>}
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
                    {setup}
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
