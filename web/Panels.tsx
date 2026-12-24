import { Fragment, useEffect, useState } from "react";
import { z } from "zod";
import { request, historySchema } from "./api";
import type { Plan } from "./api";
function PlanRows({ node, depth }: { node: Plan["Plan"]; depth: number }) {
    return (
        <>
            <tr>
                <td style={{ paddingInlineStart: 0.5 + Math.min(depth, 8) * 0.7 + "rem" }}>
                    {node["Node Type"]} {node["Relation Name"]}
                </td>
                <td>{node["Plan Rows"] ?? "—"}</td>
                <td>{node["Actual Rows"] ?? "—"}</td>
                <td>{node["Actual Loops"] ?? "—"}</td>
            </tr>
            {node.Plans?.map((child, i) => (
                <PlanRows key={i} node={child} depth={depth + 1} />
            ))}
        </>
    );
}
function Snapshot({ plan, sql }: { plan: Plan; sql: string }) {
    return (
        <div className="plan-snapshot">
            <p className="muted">
                {["Planning", "Execution"]
                    .map((k) => (typeof plan[k + " Time"] === "number" ? k + " " + plan[k + " Time"] + " ms" : ""))
                    .filter(Boolean)
                    .join(" · ")}
            </p>
            <div className="table-scroll">
                <table>
                    <thead>
                        <tr>
                            {["Node", "Est. rows", "Actual rows", "Loops"].map((k) => (
                                <th key={k}>{k}</th>
                            ))}
                        </tr>
                    </thead>
                    <tbody>
                        <PlanRows node={plan.Plan} depth={0} />
                    </tbody>
                </table>
            </div>
            <details className="plan-full">
                <summary>SQL and full plan</summary>
                <pre>{sql}</pre>
                <pre>{JSON.stringify(plan, null, 2)}</pre>
            </details>
        </div>
    );
}
function useResource<T>(path: string, schema: z.ZodType<T>) {
    const [data, setData] = useState<T>();
    const [error, setError] = useState("");
    useEffect(() => {
        let active = true;
        void request(path, schema).match(
            (value) => {
                if (active) setData(value);
            },
            (msg) => {
                if (active) setError(msg);
            },
        );
        return () => {
            active = false;
        };
    }, [path, schema]);
    return { data, error };
}
export function History({ id, plans }: { id: string; plans: boolean }) {
    const { data, error } = useResource("history?id=" + encodeURIComponent(id), historySchema);
    if (!data) return <p>{error || "Opening casebook…"}</p>;
    if (plans) {
        const items = data.filter((r) => r.plan).slice(0, 2);
        return items.length ? (
            items.map((r, i) => (
                <Fragment key={i}>
                    <h4>{i ? "Previous plan" : "Latest plan"}</h4>
                    {r.plan && <Snapshot plan={r.plan} sql={r.sql} />}
                </Fragment>
            ))
        ) : (
            <p>Use Explain to capture a plan. Your two latest plans appear here for comparison.</p>
        );
    }
    return data.length ? (
        data.map((r, i) => (
            <details key={i} className="plan-full">
                <summary>
                    {new Date(r.at).toLocaleTimeString()} · Session {r.session} · {r.action} · {r.elapsed_ms.toFixed(1)}{" "}
                    ms
                </summary>
                <pre>{r.sql}</pre>
                {!!r.rows.length && (
                    <>
                        <p>Sampled result</p>
                        <pre>{JSON.stringify({ columns: r.columns, rows: r.rows }, null, 2)}</pre>
                    </>
                )}
                {r.plan && <Snapshot plan={r.plan} sql={r.sql} />}
            </details>
        ))
    ) : (
        <p>Recorded queries and their measurements appear here after a run.</p>
    );
}
