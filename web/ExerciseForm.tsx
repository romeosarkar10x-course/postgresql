import { useState } from "react";
import { gradeSchema, request, type Quest } from "./api";
import type { Course } from "./course";

function selectedPairs(q: Quest, value: string): string[] {
    if (value) {
        try {
            const saved: unknown = JSON.parse(value);
            if (
                Array.isArray(saved) &&
                saved.length === q.prompts?.length &&
                saved.every((s) => s === "" || q.choices?.includes(s))
            )
                return saved;
        } catch {
            /* Allow a blank retry after an outdated draft. */
        }
    }
    return q.prompts?.map(() => "") ?? [];
}

export function ExerciseForm({
    course,
    q,
    onRetry,
    onSubmit,
}: {
    onSubmit: (sql: string, passed: boolean | undefined, reasoning?: string) => void;
    course: Course;
    q: Quest;
    onRetry: () => void;
}) {
    const [busy, setBusy] = useState(false);
    const [feedback, setFeedback] = useState("");
    const [passed, setPassed] = useState(false);
    const draft = course.draft(q);
    const pairs = q.mode === "matching" ? selectedPairs(q, draft.sql) : [];
    const program = q.mode === "program";
    function edit(sql: string) {
        course.edit(q, { sql });
        setFeedback("");
    }
    async function check() {
        setBusy(true);
        await course.save(q.id);
        const result = await request(q.mode, gradeSchema, { id: q.id, ...draft });
        onSubmit(draft.sql, result.isOk() ? result.value.passed : undefined, program ? undefined : draft.note);
        setBusy(false);
        setPassed(result.isOk() && result.value.passed);
        if (result.isErr()) return setFeedback(result.error);
        setFeedback(result.value.feedback);
        if (result.value.passed) {
            course.progress[q.id] = { ...draft, completed: true, assistedSolve: draft.assisted };
            course.refresh();
        }
    }
    return (
        <section className="brief decision">
            <fieldset disabled={busy}>
                {program ? (
                    <>
                        <legend>{q.area} lab</legend>
                        <label htmlFor="routine">
                            {q.area === "Server programming" ? "SQL definitions" : "SQL script"}
                        </label>
                        <textarea
                            id="routine"
                            className="routine"
                            rows={16}
                            spellCheck={false}
                            autoCapitalize="off"
                            maxLength={40000}
                            value={draft.sql}
                            onChange={(e) => edit(e.target.value)}
                        />
                        <small>
                            Each submission runs in a fresh database. The lab removes it after checking your code.
                        </small>
                    </>
                ) : q.mode === "matching" ? (
                    <>
                        <legend>Match the pairs</legend>
                        {q.prompts?.map((prompt, i) => (
                            <label className="pair" key={prompt}>
                                <span>{prompt}</span>
                                <select
                                    value={pairs[i]}
                                    onChange={(e) => {
                                        const next = [...pairs];
                                        const existing = next.indexOf(e.target.value);
                                        if (existing >= 0) next[existing] = "";
                                        next[i] = e.target.value;
                                        edit(JSON.stringify(next));
                                    }}
                                >
                                    <option value="">Choose a match</option>
                                    {q.choices?.map((option) => (
                                        <option key={option}>{option}</option>
                                    ))}
                                </select>
                            </label>
                        ))}
                        <small>Choosing a used option moves it to the new row.</small>
                    </>
                ) : (
                    <>
                        <legend>Which response fits the evidence?</legend>
                        {q.choices?.map((option) => (
                            <label key={option}>
                                <input
                                    type="radio"
                                    name="choice"
                                    checked={draft.sql === option}
                                    onChange={() => edit(option)}
                                />
                                <span>{option}</span>
                            </label>
                        ))}
                    </>
                )}
            </fieldset>
            <label htmlFor="reason">Case notes (self-review)</label>
            {!program && (
                <small>
                    Before checking, justify {q.mode === "matching" ? "each pair" : "your choice"} and rule out a
                    plausible alternative. While recording, each check includes these notes. The grader checks
                    selections only.
                </small>
            )}
            <textarea
                id="reason"
                rows={4}
                value={draft.note}
                disabled={busy}
                onChange={(e) => course.edit(q, { note: e.target.value })}
            />
            <button className="primary" disabled={busy || !draft.sql.trim() || pairs.includes("")} onClick={check}>
                {busy
                    ? "Checking…"
                    : program
                      ? q.area === "Server programming"
                          ? "Submit program"
                          : "Submit script"
                      : q.mode === "matching"
                        ? "Check matches"
                        : "Check response"}
            </button>
            <button
                className="small"
                disabled={busy}
                onClick={() => {
                    onRetry();
                    course.edit(q, { sql: "", assisted: false });
                    setFeedback("");
                    document.querySelectorAll<HTMLDetailsElement>(".brief details").forEach((el) => (el.open = false));
                }}
            >
                Retry from blank
            </button>
            <p role="status" className="run-status" data-kind={passed ? "success" : "error"}>
                {course.messages.get(q.id) || feedback}
            </p>
        </section>
    );
}
