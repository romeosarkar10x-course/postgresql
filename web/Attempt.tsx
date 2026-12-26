import { useState, type Dispatch, type SetStateAction } from "react";
import { attemptContext, attemptRecord, conceptRecord, type Attempt } from "../shared/attempt";
import { historySchema, request, type Quest } from "./api";

export function AttemptPanel({
    q,
    attempt,
    setAttempt,
    assisted,
}: {
    q: Quest;
    attempt: Attempt | undefined;
    setAttempt: Dispatch<SetStateAction<Attempt | undefined>>;
    assisted: boolean;
}) {
    const concept = q.mode === "decision" || q.mode === "matching";
    const [prediction, setPrediction] = useState("");
    const [before, setBefore] = useState("");
    const [notes, setNotes] = useState({ after: "", explanation: "", assistance: "", cleanup: "" });
    const [busy, setBusy] = useState(false);
    const [error, setError] = useState("");
    const [preview, setPreview] = useState<ReturnType<typeof attemptRecord | typeof conceptRecord>>();
    async function start() {
        setBusy(true);
        setError("");
        const result = await request("attempt?id=" + encodeURIComponent(q.id), attemptContext);
        setBusy(false);
        if (result.isErr()) return setError(result.error);
        setAttempt({
            context: result.value,
            startedAt: new Date().toISOString(),
            prediction,
            before,
            assistanceSeen: assisted,
            submissions: [],
            rebuilds: [],
        });
    }
    async function review() {
        if (!attempt) return;
        if (concept) return setPreview(conceptRecord(q, attempt, notes));
        setBusy(true);
        setError("");
        const result = await request(
            "history?id=" + encodeURIComponent(q.id) + "&after=" + attempt.context.cursor,
            historySchema,
        );
        setBusy(false);
        if (result.isErr()) return setError(result.error);
        setPreview(attemptRecord(q, attempt, result.value, notes));
    }
    function download() {
        const link = document.createElement("a");
        const url = URL.createObjectURL(new Blob([JSON.stringify(preview, null, 2)], { type: "application/json" }));
        link.href = url;
        link.download = q.id + "-attempt.json";
        link.click();
        setTimeout(() => URL.revokeObjectURL(url), 1000);
    }
    return (
        <details className="fold attempt">
            <summary>Attempt record{attempt && " · recording"}</summary>
            <p>
                {concept
                    ? "Start before checking. Change one assumption and predict both outcomes without the field guide. For independent review, use a fresh case supplied by your reviewer."
                    : "Start before running SQL."}{" "}
                Use synthetic data only. Export before leaving this quest or reloading. These fields stay in this tab.
            </p>
            <label>
                Prediction
                <textarea
                    rows={3}
                    value={prediction}
                    disabled={!!attempt || busy}
                    onChange={(e) => setPrediction(e.target.value)}
                />
            </label>
            <label>
                {concept ? "Changed case · new assumption" : "Before · starting state"}
                <textarea
                    rows={2}
                    value={before}
                    disabled={!!attempt || busy}
                    onChange={(e) => setBefore(e.target.value)}
                />
            </label>
            {!attempt ? (
                <button
                    className="small"
                    disabled={!prediction.trim() || (concept && !before.trim()) || busy}
                    onClick={start}
                >
                    Start attempt
                </button>
            ) : (
                <>
                    <p>
                        {concept
                            ? "Prediction locked. Retry clears selections and feedback. Notes and recorded checks stay. Explain the rule and its limits, cite your evidence and apply it to the changed case."
                            : "Prediction locked. Wait for runs to finish before taking a snapshot. A rebuild applies to the workbench only."}
                    </p>
                    {(["after", "explanation", "assistance", "cleanup"] as const).map((key) => (
                        <label key={key}>
                            {
                                {
                                    after: concept
                                        ? "After · compare feedback with your prediction"
                                        : "After · measured result",
                                    explanation: concept
                                        ? "Explain both cases and cite the source"
                                        : "Explain the difference",
                                    assistance: "Help used, including examples",
                                    cleanup: concept ? "Reset or remaining draft" : "Cleanup performed",
                                }[key]
                            }
                            <textarea
                                rows={2}
                                value={notes[key]}
                                disabled={busy}
                                onChange={(e) => setNotes({ ...notes, [key]: e.target.value })}
                            />
                        </label>
                    ))}
                    <button className="small" disabled={busy} onClick={review}>
                        Preview attempt
                    </button>
                    <button
                        className="small"
                        disabled={busy}
                        onClick={() => {
                            setAttempt(undefined);
                            setNotes({ after: "", explanation: "", assistance: "", cleanup: "" });
                            setBefore("");
                            setPrediction("");
                            setError("");
                        }}
                    >
                        Discard attempt
                    </button>
                    {preview && (
                        <dialog
                            ref={(el) => {
                                if (el && !el.open) el.showModal();
                            }}
                            onClose={() => setPreview(undefined)}
                        >
                            <div className="dialog-head">
                                <h2>Attempt snapshot</h2>
                                <button className="small" onClick={() => setPreview(undefined)}>
                                    Close
                                </button>
                            </div>
                            <p>
                                Check the snapshot for secrets before sharing. Automatic filtering can miss them. A
                                passing grade does not prove independent work.
                            </p>
                            {!!preview.missing.length && <p>Missing or withheld · {preview.missing.join(", ")}</p>}
                            <button className="small" onClick={download}>
                                Export attempt
                            </button>
                            <pre>{JSON.stringify(preview, null, 2)}</pre>
                        </dialog>
                    )}
                </>
            )}
            {error && <p role="alert">{error}</p>}
        </details>
    );
}
