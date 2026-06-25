# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

`still` is a browser-based virtual terminal (Rails 8) for running `claude` and shells in
multiple **tmux-backed** sessions, each optionally bound to its own **git worktree**.
Stock Rails stack: SQLite, importmap, Hotwire/Stimulus, ActionCable (async adapter, no Redis),
Propshaft. The only vendored third-party JS is xterm.js.

## Environment gotchas (read first — these will bite you)

- **Rails is pinned to 8.0.x on purpose.** The machine's Ruby is 3.3.0 (via mise); Rails 8.1
  requires Ruby ≥3.4 (uses anonymous-arg forwarding in blocks → `SyntaxError` on 3.3). Run
  generators with the explicit version, e.g. `bin/rails ...` is fine, but `rails _8.0.5_ new`
  if scaffolding. Do **not** `bundle update` to 8.1.
- **Anything touching a PTY/tmux, or booting Puma, must run with the Claude Code sandbox
  DISABLED.** The sandbox blocks pseudo-terminal allocation (`PTY.spawn` → "can't get
  Master/Slave device"), tmux pane creation, and Puma's `nice()` syscall. This includes
  `bin/rails server` and any test that opens a terminal. Plain page GETs and non-PTY code
  run fine sandboxed.
- **For headless tmux in tests, set `TMUX_TMPDIR=/private/tmp/claude`** (short + writable) so
  the tmux socket path isn't blocked / too long.
- `gem`/`bundle` print `~ is not writable` warnings (sandbox blocks `~/.gem`/`~/.bundle`);
  harmless, they fall back to a temp home.
- xterm.js is vendored via curl from jsDelivr into `vendor/javascript/` + `app/assets/stylesheets/xterm.css`
  (see README "Setup"). The importmap pin in `config/importmap.rb` is **conditional on the file
  existing**, so the app boots and all pages render before that one-time vendoring step.

## Commands

```sh
bin/rails db:prepare                 # create + migrate (SQLite)
bin/rails server                     # http://127.0.0.1:3000  (sandbox OFF)
bin/rubocop                          # lint (rails-omakase)
bin/brakeman                         # security scan

# Tests — the tmux/PTY cases need sandbox OFF + a throwaway git repo:
SMOKE_REPO=/path/to/git/repo TMUX_TMPDIR=/private/tmp/claude bin/rails test
bin/rails test test/channels/terminal_channel_test.rb          # single file
bin/rails test test/integration/sessions_flow_test.rb:NN       # single test by line
bin/rails zeitwerk:check             # verify autoloading
```

Tests skip cleanly (not error) when `SMOKE_REPO`, `tmux`, or the vendored xterm assets are
absent, so a bare `bin/rails test` stays green in a clean checkout.

## Architecture (the parts that span files)

**Source of truth = tmux + SQLite, not Rails memory.** There is no in-process session registry.
A `Session` row stores metadata (`tmux_name`, `command`, `working_directory`, `worktree_path`,
`branch`); liveness is derived on demand via `Session#alive?` → `Tmux.alive?` → `tmux has-session`.
Because of this, sessions survive Rails restarts and the design is independent of Puma worker count.

**Terminal streaming (`app/channels/terminal_channel.rb`).** Each ActionCable subscription owns
ONE `tmux attach` PTY (`PTY.spawn`), giving every browser tab an independent attach (no output
duplication). A reader thread base64-encodes PTY bytes and `ActionCable.server.broadcast`s them on
a per-connection stream `terminal:<token>`. Client→server: `input`/`resize` are **channel action
methods** (invoked by `subscription.perform("input"/"resize", …)`, NOT `receive`); `resize` sets
the PTY `winsize` → SIGWINCH → tmux resizes. **The attach starts lazily on the first
resize/input**, not in `subscribed` — tmux repaints the full screen immediately on attach, so we
wait until the subscriber is provably listening or the initial paint is lost (blank screen until
next keystroke).

**Services (`app/services/`).** `Tmux` and `GitWorktree` are stateless POROs wrapping the
`tmux` and `git worktree` CLIs. All shell-outs use `Open3.capture3` with **argv arrays** (never an
interpolated shell string). `Tmux.create` passes the command as argv after tmux's options (tmux
stops parsing its own flags at the first non-option token).

**Session creation (`SessionsController#create`).** Computes all paths (incl. the would-be worktree
path) and validates the record first, *then* performs side effects (`GitWorktree.add` →
`Tmux.create`), then saves — so a validation failure never leaves an orphaned worktree. Worktree
removal is destructive and gated behind an explicit confirm + a separate destroy param.
`command_type` (`claude`/`shell`/`custom`) maps to argv via a login shell (`<shell> -lc <command>`)
so `PATH`/env are set up for `claude`.

**Frontend (`app/javascript/controllers/terminal_controller.js`).** Stimulus eager-loads all
controllers, so xterm is **dynamically imported inside `connect()`** (not at module load) — the app
stays functional before xterm is vendored; only an open terminal needs it. Fitting is deferred to
`requestAnimationFrame` + driven by a `ResizeObserver` and gated on a non-zero container size:
calling `fitAddon.fit()` before the renderer has dimensions crashes xterm's Viewport.

**Testing the channel.** `terminal_channel_test.rb` swaps `Tmux.alive?`/`Tmux.attach_argv` (plain
method save/restore — `minitest/mock` is not loadable under this bundle) to attach a `cat` PTY
instead of real tmux, so it exercises the full subscribe → action → broadcast path without tmux.
