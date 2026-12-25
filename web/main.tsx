import { MigrationLab } from "./MigrationLab";
import "@uidex-kit/react/style.css";
import { Fragment, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { createRoot } from "react-dom/client";
import { HashRouter, Routes, Route, Navigate, Link, useParams } from "react-router-dom";
import { ResultAsync } from "neverthrow";
import { z } from "zod";
import { request, questsSchema, progressSchema, historySchema, preference } from "./api";
import type { Quest } from "./api";
import { Course } from "./course";
import { Icon } from "./Icon";
import { QuestView } from "./Quest";
import mark from "./mark.svg";

function Casebook({ course, journal }: { course: Course; journal: React.RefObject<HTMLDialogElement | null> }) {
    const [exporting, setExporting] = useState(false);
    const [error, setError] = useState("");
    const entries = course.quests.filter((q) => course.progress[q.id] || course.dirty.has(q.id));
    async function download() {
        setExporting(true);
        setError("");
        try {
            const recorded = await request("recorded-quests", z.array(z.string()));
            if (recorded.isErr()) return setError(recorded.error);
            const withRuns = new Set(recorded.value);
            const entries = [];
            for (const q of course.quests) {
                if (!course.progress[q.id] && !course.dirty.has(q.id) && !withRuns.has(q.id)) continue;
                let history: z.infer<typeof historySchema> = [];
                if (withRuns.has(q.id)) {
                    const result = await request("history?id=" + encodeURIComponent(q.id), historySchema);
                    if (result.isErr()) return setError(result.error);
                    history = result.value;
                }
                entries.push({ id: q.id, title: q.title, ...course.progress[q.id], ...course.draft(q), history });
            }
            const url = URL.createObjectURL(
                new Blob(
                    [
                        JSON.stringify(
                            {
                                course: "The Night Market Ledger",
                                exported: new Date().toISOString(),
                                entries,
                            },
                            null,
                            2,
                        ),
                    ],
                    { type: "application/json" },
                ),
            );
            const link = document.createElement("a");
            link.href = url;
            link.download = "night-market-casebook.json";
            link.click();
            setTimeout(() => URL.revokeObjectURL(url), 1000);
        } finally {
            setExporting(false);
        }
    }
    return (
        <dialog ref={journal}>
            <div className="dialog-head">
                <h2>Your casebook</h2>
                <button className="small" onClick={() => journal.current?.close()}>
                    Close
                </button>
            </div>
            {error && <p role="alert">{error}</p>}
            {entries.length ? (
                entries.map((q) => (
                    <Link className="journal-row" key={q.id} to={"/" + q.id} onClick={() => journal.current?.close()}>
                        <span>{q.title}</span>
                        <small>{course.progress[q.id]?.completed ? "Completed" : "In progress"}</small>
                    </Link>
                ))
            ) : (
                <p>Your saved queries, notes and completed quests will appear here.</p>
            )}
            <div className="dialog-foot">
                <button className="small" disabled={exporting} onClick={download}>
                    <Icon name="download" />
                    Export casebook
                </button>
            </div>
        </dialog>
    );
}
function Workshop({ course, q }: { course: Course; q: Quest }) {
    useSyncExternalStore(course.subscribe, course.snapshot);
    const [search, setSearch] = useState("");
    const term = search.trim().toLowerCase();
    const [mode, setMode] = useState("");
    const [area, setArea] = useState("");
    const [level, setLevel] = useState("");
    const [status, setStatus] = useState("");
    const filtered = course.quests.filter(
        (item) =>
            (!term ||
                [item.title, item.id, item.task, item.skill, item.act].some((field) =>
                    field.toLowerCase().includes(term),
                )) &&
            (!mode || item.mode === mode) &&
            (!area || item.area === area) &&
            (!level || item.difficulty === level) &&
            (!status ||
                (status === "Unfinished"
                    ? !course.progress[item.id]?.completed
                    : course.progress[item.id]?.assistedSolve)),
    );
    const [rail, setRail] = useState(false);
    const browse = useRef<HTMLButtonElement>(null);
    const close = useRef<HTMLButtonElement>(null);
    const journal = useRef<HTMLDialogElement>(null);
    const previous = useRef(q.id);
    useEffect(() => {
        if (previous.current !== q.id) {
            const section = document.getElementById("quest");
            section?.focus({ preventScroll: true });
            section?.scrollIntoView({ block: "start" });
            previous.current = q.id;
            setRail(false);
        }
    }, [q]);
    useEffect(() => {
        if (rail) close.current?.focus();
    }, [rail]);
    const count = course.quests.filter((item) => course.progress[item.id]?.completed).length;
    function closeRail() {
        setRail(false);
        browse.current?.focus();
    }
    return (
        <div
            onKeyDown={(e) => {
                if (e.key === "Escape" && rail) closeRail();
            }}
        >
            <a
                className="skip"
                href="#quest"
                onClick={(e) => {
                    e.preventDefault();
                    document.getElementById("quest")?.focus();
                }}
            >
                Skip to quest
            </a>
            <header className="appbar">
                <div className="identity">
                    <img src={mark} width="35" height="35" alt="" />
                    <span>Records Office</span>
                </div>
                <div className="bar-actions">
                    <button
                        ref={browse}
                        className="quiet mobile-log"
                        aria-controls="rail"
                        aria-expanded={rail}
                        onClick={() => setRail(!rail)}
                    >
                        <Icon name="list" />
                        Quest log
                    </button>
                    <button className="quiet" onClick={() => journal.current?.showModal()}>
                        <Icon name="book" />
                        Casebook
                    </button>
                    <span className="connection connected" role="status">
                        Local workshop
                    </span>
                </div>
            </header>
            <div className="layout">
                <aside className={"rail" + (rail ? " open" : "")} id="rail" aria-label="Quest navigation">
                    <div className="rail-heading">
                        <h2>Quest log</h2>
                        <button ref={close} className="quiet mobile-log" onClick={closeRail}>
                            Close
                        </button>
                    </div>
                    <div className="progress-line">
                        <label htmlFor="course-progress">Course progress</label>
                        <span>
                            {count} / {course.quests.length}
                        </span>
                    </div>
                    <progress id="course-progress" max={course.quests.length} value={count} />
                    <details className="filters">
                        <summary>Filter quests ({filtered.length})</summary>
                        <label>
                            Search quests
                            <input type="search" value={search} onChange={(e) => setSearch(e.target.value)} />
                        </label>
                        {[
                            {
                                name: "Assessment",
                                value: mode,
                                set: setMode,
                                options: new Set(course.quests.map((x) => x.mode)),
                            },
                            {
                                name: "Skill",
                                value: area,
                                set: setArea,
                                options: new Set(course.quests.map((x) => x.area)),
                            },
                            {
                                name: "Difficulty",
                                value: level,
                                set: setLevel,
                                options: new Set(course.quests.map((x) => x.difficulty)),
                            },
                            {
                                name: "Progress",
                                value: status,
                                set: setStatus,
                                options: ["Unfinished", "Assisted solves"],
                            },
                        ].map(({ name, value, set, options }) => (
                            <label key={name}>
                                {name}
                                <select value={value} onChange={(e) => set(e.target.value)}>
                                    <option value="">All</option>
                                    {Array.from(options).map((option) => (
                                        <option key={option}>{option}</option>
                                    ))}
                                </select>
                            </label>
                        ))}
                    </details>
                    <details className="production">
                        <summary>Production skills</summary>
                        <p>
                            <Link onClick={() => setRail(false)} to="/migrate-shop">
                                Database migration in the browser
                            </Link>
                        </p>
                        <p>
                            <Link onClick={() => setRail(false)} to="/migrate-shop?lab=backups">
                                Production rehearsals in the browser
                            </Link>
                        </p>
                        <p>
                            Open a quest, then run its drill in a terminal from the course directory. Docker creates a
                            disposable cluster.
                        </p>
                        {[
                            ["recovery-watch", "Backups and deleted rows", "./fieldwork/run.sh rescue"],
                            [
                                "last-commit",
                                "Point-in-time recovery",
                                "docker compose --profile fieldwork run --rm recovery",
                            ],
                            ["stock-floor", "Migrations under load", "./fieldwork/run.sh rollout"],
                            ["blocked-clerk", "Blocking and retries", "./fieldwork/run.sh contention"],
                            [
                                "gate-index",
                                "Query performance",
                                "docker compose --profile fieldwork run --rm benchmark",
                            ],
                            ["merchant-window", "Roles and failover", "./fieldwork/run.sh operations"],
                        ].map(([id, label, command]) => (
                            <p key={id}>
                                <Link onClick={() => setRail(false)} to={"/" + id}>
                                    {label}
                                </Link>
                                <code>{command}</code>
                            </p>
                        ))}
                        <p>See the production skills path in README.md for predictions and acceptance checks.</p>
                    </details>
                    <nav id="quest-list" aria-label="Course quests">
                        {!filtered.length && <p>No matches. Try a shorter search or clear a filter.</p>}
                        {Array.from(new Set(filtered.map((item) => item.track))).map((track) => {
                            const list = filtered.filter((item) => item.track === track);
                            return (
                                <details
                                    className="track"
                                    key={track}
                                    open={track === q.track || !!(area || level || status || term || mode)}
                                >
                                    <summary>
                                        <Icon
                                            name={
                                                track === "Campaign"
                                                    ? "flag"
                                                    : track === "Internals"
                                                      ? "layers"
                                                      : "compass"
                                            }
                                        />
                                        {track}
                                    </summary>
                                    {list.map((item, i) => (
                                        <Fragment key={item.id}>
                                            {item.act !== list[i - 1]?.act && (
                                                <div className="act-name">{item.act}</div>
                                            )}
                                            <Link
                                                className={
                                                    "quest-link" + (course.progress[item.id]?.completed ? " done" : "")
                                                }
                                                aria-label={
                                                    course.progress[item.id]?.completed
                                                        ? item.title + " · completed"
                                                        : undefined
                                                }
                                                aria-current={q.id === item.id}
                                                to={"/" + item.id}
                                                onClick={() => setRail(false)}
                                            >
                                                <span className="step" />
                                                <span>{item.title}</span>
                                            </Link>
                                        </Fragment>
                                    ))}
                                </details>
                            );
                        })}
                    </nav>
                </aside>
                <main>
                    <section className="cover" aria-labelledby="campaign-title">
                        <div className="cover-content">
                            <h1 id="campaign-title">
                                The Night
                                <br />
                                <em>Market Ledger</em>
                            </h1>
                            <p>A PostgreSQL role-playing course</p>
                        </div>
                    </section>
                    {q.mode === "lab" ? (
                        <MigrationLab key={q.id} course={course} q={q} />
                    ) : (
                        <QuestView key={q.id} course={course} q={q} />
                    )}
                </main>
            </div>
            <Casebook course={course} journal={journal} />
        </div>
    );
}
function CourseRoute({ course }: { course: Course }) {
    const { id } = useParams();
    const quest = course.quests.find((q) => q.id === id);
    if (quest) return <Workshop course={course} q={quest} />;
    const saved = preference("quest", z.string(), "");
    const fallback = course.quests.find((q) => q.id === saved) ?? course.quests[0];
    return fallback ? <Navigate replace to={"/" + fallback.id} /> : null;
}
function App() {
    const [course, setCourse] = useState<Course>();
    const [error, setError] = useState("");
    const [attempt, setAttempt] = useState(0);
    useEffect(() => {
        let active = true;
        void ResultAsync.combine([request("quests", questsSchema), request("progress", progressSchema)] as const).match(
            ([quests, progress]) => {
                if (active) setCourse(new Course(quests, progress));
            },
            (msg) => {
                if (active) setError(msg);
            },
        );
        return () => {
            active = false;
        };
    }, [attempt]);
    if (!course)
        return (
            <main className="load" role="status">
                {error ? (
                    <>
                        <p>{error}</p>
                        <button
                            className="small"
                            onClick={() => {
                                setError("");
                                setAttempt(attempt + 1);
                            }}
                        >
                            Try again
                        </button>
                    </>
                ) : (
                    "Opening the ledger…"
                )}
            </main>
        );
    return (
        <Routes>
            <Route path="/:id?" element={<CourseRoute course={course} />} />
            <Route path="*" element={<Navigate replace to="/" />} />
        </Routes>
    );
}
const root = document.getElementById("root");
if (root)
    createRoot(root).render(
        <HashRouter>
            <App />
        </HashRouter>,
    );
