# Root agent workflow

- Manage work from `HANDOFF.md`. Read the relevant roadmap section and inspect staged, unstaged and untracked changes
  before assigning work. Preserve existing work and identify which changes belong to the next task.
- Delegate all handoff implementation, including fixes, tests and documentation. The root agent plans, reviews, verifies
  and commits. It must not implement handoff tasks itself.
- Split the work into independently verifiable changes. Spawn one fresh `gpt-6.3-astra` agent per change with
  `reasoning_effort="medium"` and `fork_turns="none"`. Never run agents in parallel.
- Give the agent only the context needed for its task, including relevant files, existing changes, scope and checks.
  Tell it to leave changes uncommitted and avoid further delegation.
- Review the full diff and verify the results. Send corrections back to the same agent. Commit only the reviewed change
  and verify the commit before spawning the next agent.

# Git commits

- Always use `Codex <codex@openai.com>` as both author and committer. Never commit under the user's identity.
- Disable signing for each agent commit. Leave the user's Git configuration unchanged.
- Use command-scoped settings for every commit, including amendments.

```sh
git -c user.name=Codex -c user.email=codex@openai.com -c commit.gpgSign=false commit -m "Describe the change"
```

- Verify both identities and the unsigned status with `git log -1 --format='%an <%ae> | %cn <%ce> | %G?'`. The signature
  status should be `N`.
