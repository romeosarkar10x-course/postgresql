import { z } from "zod";
import { labAction, labResponse, rehearsalInput } from "../shared/contracts.ts";
import { LabError } from "./sql.ts";

const payload = z.strictObject({
    id: z.literal("migrate-shop"),
    command: z.string().trim().min(1).max(2048).optional(),
});

export async function migration(path: string, input: unknown) {
    const action = labAction.parse(path.slice("/api/lab/".length));
    let body;
    if (action === "rehearse") {
        const { template, retest } = rehearsalInput.extend({ id: payload.shape.id }).parse(input);
        body = { template, retest };
    } else {
        const { command } = payload.parse(input);
        if ((action === "command") !== !!command) throw new LabError("Check the command.");
        body = command ? { command } : {};
    }
    const manager = process.env.LAB_MANAGER_URL;
    if (!manager) throw new LabError("Labs are disabled. Start the course with compose.labs.yaml as described below.");
    const response = await fetch(manager + "/" + action, {
        method: action === "status" ? "GET" : "POST",
        headers: { "Content-Type": "application/json" },
        body: action === "status" ? null : JSON.stringify(body),
        redirect: "error",
        signal: AbortSignal.timeout(120000),
    }).catch(() => {
        throw new LabError("Lab manager unavailable. Check its Compose logs and refresh lab status.");
    });
    const result = labResponse.parse(await response.json());
    if (!response.ok && !result.error) throw new LabError("Lab manager request failed.");
    return result;
}
