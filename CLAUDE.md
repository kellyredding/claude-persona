# claude-persona

A single Crystal binary that launches Claude Code from TOML personas; there's no app. `README.md` is for users, `CONTRIBUTING.md` for development, `RELEASING.md` for releases.

## Branches and releases

- Work lands on `development`. `main` is the release branch and only fast-forwards to it: never commit on `main`.
- No pull requests for the maintainer's own work; a contribution is a pull request against `development`.
- Kelly releases with `bin/release`. **Agents never tag or publish unless Kelly asks in his own words.** `bin/release --dry-run` is fine.
- `scripts/update.sh` is fetched from `main` by every install, so a change is live when `main` moves. Test it first: run a copy under `/bin/bash` (3.2) with a sandboxed `HOME` and a `PATH` holding a copy of the binary. For a release that doesn't exist yet, point the copy's `GITHUB_API` and `GITHUB_RELEASES` at `file://` paths.

## Building

- **`make check` rewrites source:** `dev` runs the formatter first. Read the diff afterwards.
- `dev` runs `shards install` because this project has a dependency (`toml.cr`). Keep it.

## Specs

- Spawn the binary only through `run_binary` in `spec/spec_helper.cr`, and write a launch spec through `run_with_fake_claude`. Never hand-roll a `Process.run` in a spec: extend the helper or pass `extra_env`.
- The binary's paths, for isolation:

| Variable | Falls back to |
|---|---|
| `CLAUDE_PERSONA_CONFIG_DIR` | `~/.claude-persona` |
| `CLAUDE_USER_CONFIG_PATH` | `~/.claude.json` |
| `CLAUDE_PROJECT_CONFIG_PATH` | `$PWD/.claude.json` |
| `CLAUDE_PERSONA_SKIP_CLI` | unset; when set, requiring the entry point doesn't run the program |

- The fake `claude` stays plain `/bin/bash` 3.2, with no Perl and no compiled helper. `ps -o sigignore` doesn't exist on macOS and Bash 3.2's `trap -p PIPE` prints nothing, which is why it probes SIGPIPE with `yes | head -1`.

## Code

- **A dry run can rewrite a persona:** both migrations run before the `--dry-run` branch. `spec/integration/upgrade_spec.cr` depends on it, so read that spec before changing it.
- **Nothing runs after `claude` starts.** Add no post-exit work: it would need a resident parent again.
- Errors: subclasses of `ClaudePersona::Error` sit flat in `error.cr` and build their message in the constructor.
- Every subcommand lives in `cli.cr`. If that's split, give each command a module in a `commands/` folder.
- A host asks about a persona with `show <name> --json`, never by parsing its TOML.
