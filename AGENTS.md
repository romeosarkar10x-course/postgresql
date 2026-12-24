# Git commits

- Always use `Codex <codex@openai.com>` as both author and committer. Never commit under the user's identity.
- Make agent commits unsigned with `--no-gpg-sign`. Leave the user's Git configuration unchanged.
- Set the identity explicitly for every commit, including amendments. For example, run

```sh
GIT_AUTHOR_NAME=Codex GIT_AUTHOR_EMAIL=codex@openai.com \
GIT_COMMITTER_NAME=Codex GIT_COMMITTER_EMAIL=codex@openai.com \
git commit --no-gpg-sign -m "Describe the change"
```

- Verify both identities and the unsigned status with `git log -1 --format='%an <%ae> | %cn <%ce> | %G?'`.
  The signature status should be `N`.
