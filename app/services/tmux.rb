require "open3"

# Thin wrapper around the tmux CLI. tmux is the source of truth for live
# terminal sessions, so this class is intentionally stateless. Every shell-out
# uses an argv array (never an interpolated shell string) to avoid injection.
class Tmux
  class Error < StandardError; end

  BIN = "tmux".freeze

  class << self
    # Start a detached session named `name`, running `argv` in `cwd`.
    # `argv` is passed straight through to tmux as the command (e.g.
    # ["/bin/zsh", "-lc", "claude"]); tmux stops parsing its own options at the
    # first non-option token, so leading dashes in argv go to the program.
    def create(name:, cwd:, argv:)
      run!("new-session", "-d", "-s", name, "-x", "200", "-y", "50", "-c", cwd.to_s, *argv)
      # Best-effort: hide status bar, keep session after detach, resize to the
      # most recently active client rather than the smallest attached one.
      quiet("set-option", "-t", name, "status", "off")
      quiet("set-option", "-t", name, "destroy-unattached", "off")
      quiet("set-window-option", "-t", name, "aggressive-resize", "on")
      true
    end

    def alive?(name)
      _out, _err, status = capture("has-session", "-t", name)
      status.success?
    end

    def kill(name)
      quiet("kill-session", "-t", name)
      true
    end

    # argv used by TerminalChannel to attach a PTY to this session.
    def attach_argv(name)
      ["env", "TERM=xterm-256color", BIN, "attach-session", "-t", name]
    end

    private

    def run!(*args)
      out, err, status = capture(*args)
      raise Error, "tmux #{args.join(' ')} failed: #{err.presence || out}" unless status.success?

      out
    end

    def quiet(*args)
      capture(*args)
    end

    def capture(*args)
      Open3.capture3(BIN, *args)
    end
  end
end
