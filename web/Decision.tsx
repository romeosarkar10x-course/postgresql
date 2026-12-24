import { useState } from "react";
import { gradeSchema, request, type Quest } from "./api";
import type { Course } from "./course";

export function Decision({ course, q }: { course: Course; q: Quest }) {
    const [busy, setBusy] = useState(false);
    const [feedback, setFeedback] = useState("");
    const draft = course.draft(q);
    async function check() {
        setBusy(true);
        await course.save(q.id);
        const result = await request("decision", gradeSchema, { id: q.id, ...draft });
        setBusy(false);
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
                <legend>Which response fits the evidence?</legend>
                {q.choices?.map((option) => (
                    <label key={option}>
                        <input
                            type="radio"
                            name="choice"
                            checked={draft.sql === option}
                            onChange={() => {
                                course.edit(q, { sql: option });
                                setFeedback("");
                            }}
                        />
                        <span>{option}</span>
                    </label>
                ))}
            </fieldset>
            <label htmlFor="reason">Case notes (self-review)</label>
            <textarea
                id="reason"
                rows={4}
                value={draft.note}
                disabled={busy}
                onChange={(e) => course.edit(q, { note: e.target.value })}
            />
            <button className="primary" disabled={busy || !draft.sql} onClick={check}>
                Check response
            </button>
            <button
                className="small"
                disabled={busy}
                onClick={() => {
                    course.edit(q, { sql: "", assisted: false });
                    setFeedback("");
                }}
            >
                Retry from blank
            </button>
            <p role="status">{course.messages.get(q.id) || feedback}</p>
        </section>
    );
}
