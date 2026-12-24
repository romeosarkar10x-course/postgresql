import { z } from "zod";
import { request, store, preference, okSchema, draftSchema } from "./api";
import type { Draft, Quest, progressSchema } from "./api";

export class Course {
    private version = 0;
    private listeners = new Set<() => void>();
    subscribe = (listener: () => void) => {
        this.listeners.add(listener);
        return () => {
            this.listeners.delete(listener);
        };
    };
    snapshot = () => this.version;
    refresh() {
        this.version++;
        this.listeners.forEach((listener) => listener());
    }
    readonly drafts = new Map<string, Draft>();
    readonly dirty = new Set<string>();
    readonly messages = new Map<string, string>();
    private timers = new Map<string, ReturnType<typeof setTimeout>>();
    private writes = new Map<string, Promise<void>>();
    constructor(
        readonly quests: Quest[],
        readonly progress: z.infer<typeof progressSchema>,
    ) {
        for (const q of quests) {
            const saved = preference("backup:" + q.id, draftSchema.nullable(), null);
            this.drafts.set(q.id, saved ?? progress[q.id] ?? { sql: q.starter, note: "" });
            if (saved) this.dirty.add(q.id);
        }
    }
    draft(q: Quest) {
        return this.drafts.get(q.id) ?? { sql: q.starter, note: "" };
    }
    edit(q: Quest, change: Partial<Draft>) {
        const draft = { ...this.draft(q), ...change };
        this.drafts.set(q.id, draft);
        this.dirty.add(q.id);
        store("backup:" + q.id, draft);
        clearTimeout(this.timers.get(q.id));
        this.timers.set(
            q.id,
            setTimeout(() => this.save(q.id), 850),
        );
        this.refresh();
    }
    save(id: string) {
        const draft = this.drafts.get(id);
        if (!draft || !this.dirty.has(id)) return this.writes.get(id);
        clearTimeout(this.timers.get(id));
        const pending = (this.writes.get(id) ?? Promise.resolve()).then(async () => {
            const result = await request("progress", okSchema, { id, ...draft });
            if (result.isOk()) {
                this.messages.delete(id);
                this.progress[id] = {
                    ...this.progress[id],
                    ...draft,
                    completed: this.progress[id]?.completed ?? false,
                };
                if (this.drafts.get(id) === draft) {
                    this.dirty.delete(id);
                    store("backup:" + id, null);
                }
            } else this.messages.set(id, "Draft saved in this browser. " + result.error);
            this.refresh();
        });
        this.writes.set(id, pending);
        return pending;
    }
}
