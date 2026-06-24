require "test_helper"

class TerminalChannelTest < ActionCable::Channel::TestCase
  # Uses `cat` as a stand-in PTY program (it echoes its input), so these tests
  # exercise the real subscribe -> action -> broadcast path without needing tmux.
  # The PTY attach starts lazily on the first resize/input, so the fake must stay
  # active while those run (start_pty calls Tmux.attach_argv).
  setup do
    @session = Session.create!(
      name: "ctest", command_type: "shell", command: "cat",
      working_directory: Dir.pwd, tmux_name: "ctest-#{SecureRandom.hex(4)}"
    )
  end

  teardown do
    subscription.unsubscribe_from_channel if defined?(subscription) && subscription
  rescue StandardError
    # best effort: stop the reader thread / cat process
  end

  test "subscribes and opens a per-connection terminal stream" do
    with_fake_tmux { subscribe session_id: @session.id }
    assert subscription.confirmed?
    assert_has_stream "terminal:#{token}"
  end

  test "rejects when the session is not alive" do
    with_fake_tmux(alive: false) { subscribe session_id: @session.id }
    assert subscription.rejected?
  end

  test "first resize starts the attach and pty output is broadcast" do
    with_fake_tmux do
      subscribe session_id: @session.id
      perform :resize, cols: 80, rows: 24 # starts the attach (cat)
      perform :input, data: "ping-12345\n"
    end

    30.times { break if broadcasts("terminal:#{token}").any?; sleep 0.1 }
    assert broadcasts("terminal:#{token}").any?, "expected echoed pty output to be broadcast"
  end

  test "resize action does not raise" do
    assert_nothing_raised do
      with_fake_tmux do
        subscribe session_id: @session.id
        perform :resize, cols: 100, rows: 30
      end
    end
  end

  private

  def token
    subscription.instance_variable_get(:@token)
  end

  # Swap Tmux's tmux-touching methods for the duration of the block so the
  # channel attaches a plain `cat` pty instead of a real tmux session.
  def with_fake_tmux(alive: true)
    orig_alive = Tmux.method(:alive?)
    orig_argv  = Tmux.method(:attach_argv)
    Tmux.define_singleton_method(:alive?) { |_name| alive }
    Tmux.define_singleton_method(:attach_argv) { |_name| ["cat"] }
    yield
  ensure
    Tmux.define_singleton_method(:alive?, orig_alive)
    Tmux.define_singleton_method(:attach_argv, orig_argv)
  end
end
