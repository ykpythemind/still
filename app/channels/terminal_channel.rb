require "pty"
require "io/console"
require "base64"

# Streams a tmux session to the browser. Each subscription owns ONE
# `tmux attach` PTY, so multiple browser tabs viewing the same session get
# independent attaches (no duplicated output). The tmux session itself survives
# detach and Rails restarts.
#
# The attach is started lazily on the first client message (resize/input), not
# in `subscribed`: tmux paints a full-screen redraw immediately on attach, so we
# wait until the subscriber is provably ready to receive it (otherwise the
# initial paint is broadcast before the client is listening and the screen looks
# blank until the next keystroke).
#
# `input` and `resize` are channel actions invoked by the client via
# subscription.perform("input"/"resize", data).
class TerminalChannel < ApplicationCable::Channel
  def subscribed
    @session = Session.find_by(id: params[:session_id])
    return reject unless @session&.alive?

    @token = SecureRandom.hex(16)
    stream_from stream_name
  end

  def unsubscribed
    stop_pty
  end

  # subscription.perform("input", { data: "..." })
  def input(data)
    start_pty unless @reader
    write_to_pty(data["data"].to_s)
  end

  # subscription.perform("resize", { cols:, rows: })
  def resize(data)
    cols = data["cols"].to_i
    rows = data["rows"].to_i
    start_pty(cols, rows) unless @reader
    resize_pty(cols, rows)
  end

  private

  def stream_name
    "terminal:#{@token}"
  end

  def start_pty(cols = 0, rows = 0)
    @reader, @writer, @pid = PTY.spawn(*Tmux.attach_argv(@session.tmux_name))
    @reader.set_encoding(Encoding::BINARY)
    @reader.winsize = [rows, cols] if cols.positive? && rows.positive?

    @reader_thread = Thread.new do
      Thread.current.abort_on_exception = false
      begin
        loop do
          chunk = @reader.readpartial(8192)
          ActionCable.server.broadcast(stream_name, { data: Base64.strict_encode64(chunk) })
        end
      rescue EOFError, Errno::EIO, IOError
        # pty closed: tmux detached or the session ended
      ensure
        ActionCable.server.broadcast(stream_name, { type: "exit" })
      end
    end
  end

  def stop_pty
    @reader_thread&.kill
    begin
      Process.kill("TERM", @pid) if @pid
    rescue Errno::ESRCH
      # attach client already gone
    end
    @reader&.close
    @writer&.close
  rescue IOError
    # ignore close-on-closed errors
  end

  def write_to_pty(str)
    @writer&.write(str)
  rescue Errno::EIO, IOError
    # client gone
  end

  def resize_pty(cols, rows)
    return unless @reader && cols.positive? && rows.positive?

    @reader.winsize = [rows, cols]
  rescue IOError, Errno::EIO
    # ignore: pty may have closed between messages
  end
end
