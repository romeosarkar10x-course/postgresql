import { z } from "zod";
import { request, store, preference, okSchema, draftSchema, resultSchema } from "./api";
import type { Draft, Quest, QueryResult, Session, Action, progressSchema } from "./api";

export class Course {
  private version = 0;
  private listeners = new Set<() => void>();
  subscribe = (listener: () => void) => {
    this.listeners.add(listener);
    return () => { this.listeners.delete(listener); };
  };
  snapshot = () => this.version;
  refresh() { this.version++; this.listeners.forEach(listener => listener()); }
  readonly drafts = new Map<string,Draft>();
  readonly dirty = new Set<string>();
  readonly busy = new Set<string>();
  readonly results = new Map<string, QueryResult | string>();
  readonly messages = new Map<string,string>();
  private timers = new Map<string,ReturnType<typeof setTimeout>>();
  private writes = new Map<string,Promise<void>>();
  constructor(readonly quests: Quest[], readonly progress: z.infer<typeof progressSchema>) {
    for (const q of quests) {
      const saved = preference("backup:"+q.id, draftSchema.nullable(), null);
      this.drafts.set(q.id,saved ?? progress[q.id] ?? {sql:q.starter,note:""});
      if (saved) this.dirty.add(q.id);
    }
  }
  draft(q: Quest) { return this.drafts.get(q.id) ?? {sql:q.starter,note:""}; }
  edit(q: Quest, change: Partial<Draft>) {
    const draft = {...this.draft(q), ...change};
    this.drafts.set(q.id,draft);
    this.dirty.add(q.id);
    store("backup:"+q.id,draft);
    clearTimeout(this.timers.get(q.id));
    this.timers.set(q.id,setTimeout(() => this.save(q.id),850));
    this.refresh();
  }
  save(id: string) {
    const draft = this.drafts.get(id);
    if (!draft || !this.dirty.has(id)) return this.writes.get(id);
    clearTimeout(this.timers.get(id));
    const pending = (this.writes.get(id) ?? Promise.resolve()).then(async () => {
      const result = await request("progress",okSchema,{id,...draft});
      if (result.isOk()) {
        this.progress[id] = {...draft,completed:this.progress[id]?.completed ?? false};
        if (this.drafts.get(id) === draft) {
          this.dirty.delete(id);
          store("backup:"+id,null);
        }
      } else this.messages.set(id,"Draft saved in this browser. "+result.error);
      this.refresh();
    });
    this.writes.set(id,pending);
    return pending;
  }
  async run(q: Quest, session: Session, sql: string, action: Action) {
    const key = q.id+":"+session;
    if (this.busy.has(key)) return;
    this.busy.add(key);
    this.messages.set(key,action === "submit" ? "Checking your evidence…" : "Query running…");
    this.refresh();
    const draft = this.draft(q);
    await this.save(q.id);
    const result = await request("run",resultSchema,{id:q.id,session,sql,action,note:draft.note});
    this.busy.delete(key);
    if (result.isOk()) {
      this.results.set(key,result.value);
      this.messages.set(key,result.value.feedback);
      if (result.value.passed) this.progress[q.id] = {...this.draft(q),completed:true};
    } else {
      this.results.set(key,result.error);
      this.messages.set(key,"Statement could not complete.");
    }
    this.refresh();
    return result;
  }
}
