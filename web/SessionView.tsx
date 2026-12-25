import { useEffect, useState, useLayoutEffect, useRef, useSyncExternalStore } from "react";
import { DatabaseExplorer, ExplorerSettings, Results, SqlEditor, type Explorer } from "@uidex-kit/react";
import { DatabaseClient } from "@uidex-kit/client";
import { connectWebSocket } from "@uidex-kit/transport-ws/browser";
import { request, tokenSchema, actionIdSchema, gradeSchema, type Quest, type Session } from "./api";
import type { Course } from "./course";

type Props = {
    course: Course;
    q: Quest;
    session: Session;
    active: boolean;
    step: { sql: string } | undefined;
    onPlan: () => void;
    onSubmit: (sql: string, passed: boolean | undefined) => void;
    onRun: () => void;
};
type Live = { client: DatabaseClient; generation: string };
function SqlPanel({ explorer, bind }: { explorer: Explorer; bind: (e: Explorer) => void }) {
    useLayoutEffect(() => bind(explorer), [bind, explorer]);
    return (
        <div className="sql-split">
            <SqlEditor explorer={explorer} fillHeight />
            <Results explorer={explorer} />
        </div>
    );
}
function Actions({
    explorer,
    live,
    course,
    q,
    session,
    active,
    step,
    onPlan,
    onSubmit,
    onRun,
}: Props & { explorer: Explorer; live: Live }) {
    const { connection, draft, activeTab, dataTabs, runningTab, problem } = useSyncExternalStore(
        explorer.store.subscribe,
        explorer.store.getState,
    );
    const [busy, setBusy] = useState(false);
    const mounted = useRef(true);
    const loaded = useRef<Props["step"]>(undefined);
    const settings = useRef<HTMLDialogElement>(null);
    useEffect(
        () => () => {
            mounted.current = false;
        },
        [],
    );
    useEffect(() => {
        if (connection && step && step !== loaded.current) {
            loaded.current = step;
            explorer.addTab(step.sql);
        }
    }, [connection, step, explorer]);
    const data = dataTabs.has(activeTab);
    useEffect(() => {
        if (active && connection && !data && course.draft(q).sql !== draft) course.edit(q, { sql: draft });
    }, [active, connection, data, draft, course, q]);
    useEffect(
        () =>
            explorer.store.subscribe((state, previous) => {
                if (previous.runningTab !== null && state.runningTab === null) onRun();
            }),
        [explorer, onRun],
    );
    const disabled = !connection || data || busy || runningTab !== null || !draft.trim();
    async function run(action: "explain" | "submit") {
        const base = { id: q.id, session, generation: live.generation };
        const key = q.id + ":" + session;
        const { note, conclusion } = course.draft(q);
        function applyGrade(result: { passed: boolean; feedback: string }) {
            if (action === "submit") onSubmit(draft, result.passed);
            course.messages.set(key, result.feedback);
            if (result.passed)
                course.progress[q.id] = {
                    ...course.draft(q),
                    completed: true,
                    assistedSolve: course.draft(q).assisted,
                };
        }
        setBusy(true);
        course.messages.delete(key);
        course.refresh();
        try {
            await course.save(q.id);
            if (action === "submit" && q.mode === "change") {
                const grade = await request("change", gradeSchema, { ...base, sql: draft });
                if (grade.isErr()) throw Error(grade.error);
                applyGrade(grade.value);
                onRun();
                return;
            }
            const prepared = await request("action", actionIdSchema, {
                ...base,
                sql: draft,
                action,
                note,
                conclusion,
            });
            if (prepared.isErr()) throw Error(prepared.error);
            if (!mounted.current || explorer.store.getState().activeTab !== activeTab) return;
            const { actionId } = prepared.value;
            await explorer.run("/*ledger:" + actionId + "*/");
            if (!mounted.current) return;
            const result = await request("finish", gradeSchema, {
                ...base,
                actionId,
            });
            if (!mounted.current) return;
            if (result.isErr()) throw Error(result.error);
            applyGrade(result.value);
            if (action === "explain") onPlan();
        } catch (e) {
            if (action === "submit") onSubmit(draft, undefined);
            if (mounted.current && e instanceof Error) course.messages.set(key, e.message);
        } finally {
            if (mounted.current) {
                setBusy(false);
                course.refresh();
            }
        }
    }
    return (
        <>
            <div className="toolbar">
                <button className="small" onClick={() => settings.current?.showModal()}>
                    Editor settings
                </button>
                <button className="small" disabled={disabled} onClick={() => run("explain")}>
                    Explain
                </button>
                <button className="primary submit" disabled={disabled} onClick={() => run("submit")}>
                    Submit
                </button>
            </div>
            {problem?.sqlState && <div className="run-status">SQLSTATE {problem.sqlState}</div>}
            <dialog ref={settings}>
                <div className="dialog-head">
                    <h2>Editor settings</h2>
                    <button className="small" onClick={() => settings.current?.close()}>
                        Close
                    </button>
                </div>
                <ExplorerSettings />
            </dialog>
        </>
    );
}
export function SessionView(props: Props) {
    const { course, q, session } = props;
    const [initialSql] = useState(() => course.draft(q).sql);
    const [live, setLive] = useState<Live>();
    const [explorer, bind] = useState<Explorer>();
    const [error, setError] = useState("");
    const [attempt, retry] = useState(0);
    useEffect(
        () =>
            explorer?.store.subscribe((state) => {
                if (state.problem?.kind === "disconnect" || state.problem?.kind === "outcomeUnknown") {
                    setError(
                        state.problem.message +
                            " Open transactions may have been lost. Inspect the database before retrying.",
                    );
                }
            }),
        [explorer],
    );
    useEffect(() => {
        let disposed = false;
        let client: DatabaseClient | undefined;
        async function open() {
            const auth = await request("token", tokenSchema, { id: q.id, session });
            if (disposed) return;
            if (auth.isErr()) {
                setError(auth.error);
                return;
            }
            const transport = await connectWebSocket("ws://" + location.host + "/rpc", auth.value.token);
            if (transport.isErr()) {
                if (!disposed) setError(transport.error.message);
                return;
            }
            client = new DatabaseClient(transport.value);
            if (disposed) {
                client.dispose();
                return;
            }
            client.onDisconnect(() => {
                if (!disposed)
                    setError(
                        "Session disconnected. Open transactions were lost. Check any pending writes before retrying.",
                    );
            });
            setLive({ client, generation: auth.value.generation });
        }
        void open();
        return () => {
            disposed = true;
            client?.dispose();
        };
    }, [q.id, session, attempt]);
    if (error)
        return (
            <div role="alert" className="run-status">
                {error}
                <button
                    className="small"
                    onClick={() => {
                        setLive(undefined);
                        bind(undefined);
                        setError("");
                        retry((n) => n + 1);
                    }}
                >
                    Reconnect
                </button>
            </div>
        );
    if (!live)
        return (
            <div role="status" className="run-status">
                Opening session {session}…
            </div>
        );
    return (
        <>
            <DatabaseExplorer.Root
                client={live.client}
                mode="fullSql"
                initialSql={initialSql}
                draftStorageKey={"ledger:" + q.id + ":" + session}
                initialSidebar={{ open: false, width: 210 }}
            >
                <DatabaseExplorer.Sidebar />
                <DatabaseExplorer.Workspace>
                    {(explorer) => <SqlPanel explorer={explorer} bind={bind} />}
                </DatabaseExplorer.Workspace>
            </DatabaseExplorer.Root>
            {explorer && <Actions {...props} live={live} explorer={explorer} />}
        </>
    );
}
