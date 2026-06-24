# still

A browser-based virtual terminal for running **Claude Code** (and shells) in
multiple, persistent sessions — each optionally bound to its own **git worktree**
so you can run several agents on different branches in parallel.

Built with stock Rails 8: SQLite, Hotwire/Stimulus, importmap, ActionCable
(async adapter). The only non-default dependency is xterm.js (the browser
terminal renderer), vendored into `vendor/javascript`.

## How it works

```
browser (xterm.js) ──ws──> TerminalChannel ──PTY──> tmux attach ──> claude / shell
                                                       │
                                                       └ tmux server (outside Rails)
                                                            └ session cwd = a git worktree
```

- **Each session is a tmux session.** It survives Rails restarts and can be
  re-attached from the browser *or* a real terminal (`tmux attach -t <name>`).
- **State lives in tmux + SQLite**, not in Rails process memory. Liveness is
  read on demand via `tmux has-session`.
- **Worktrees are app-managed**: register a repo as a Project, then a new session
  can create a fresh `git worktree` + branch automatically.

## Requirements

`tmux`, `git`, and (for claude sessions) the `claude` CLI on `PATH`. Ruby 3.3,
SQLite. All shell-outs (`tmux`, `git`) use argv arrays — no shell interpolation.

## Setup

```sh
bin/rails db:prepare

# One-time: vendor the xterm.js terminal renderer (the app boots without this,
# but terminals only render once these files exist).
curl -sL -o vendor/javascript/xterm.js       "https://cdn.jsdelivr.net/npm/@xterm/xterm@5/+esm"
curl -sL -o vendor/javascript/addon-fit.js    "https://cdn.jsdelivr.net/npm/@xterm/addon-fit@0/+esm"
curl -sL -o app/assets/stylesheets/xterm.css  "https://cdn.jsdelivr.net/npm/@xterm/xterm@5/css/xterm.css"
```

## Run

```sh
bin/rails server          # http://127.0.0.1:3000
```

1. **Projects** → add a git repository.
2. **New session** → pick `claude` / `shell` / custom, choose a project, and
   optionally "create a new git worktree" with a branch name.
3. Open the session to get a live terminal. Create more for parallel work.

## Security

This is a **local, single-user dev tool**: it runs arbitrary commands and git
operations on your machine, with no authentication. Bind it to localhost only
and do not expose it to a network. Removing a worktree is destructive
(uncommitted changes there are lost) and is gated behind an explicit confirm.

## Tests

```sh
SMOKE_REPO=/path/to/a/git/repo bin/rails test
```

`test/integration/sessions_flow_test.rb` covers the full create → view →
stop + worktree-remove flow. The tmux/worktree cases skip unless `SMOKE_REPO`,
`tmux`, and the vendored xterm assets are all present.
