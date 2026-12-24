# Git commits

- Always use `Codex <codex@openai.com>` as both author and committer. Never commit under the user's identity.
- Disable signing for each agent commit. Leave the user's Git configuration unchanged.
- Use command-scoped settings for every commit, including amendments.

```sh
git -c user.name=Codex -c user.email=codex@openai.com -c commit.gpgSign=false commit -m "Describe the change"
```

- Verify both identities and the unsigned status with `git log -1 --format='%an <%ae> | %cn <%ce> | %G?'`.
  The signature status should be `N`.
