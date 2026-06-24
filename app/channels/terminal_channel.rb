require "pty"
require "io/console"
require "base64"

# Streams a tmux session to the browser. Each subscription owns ONE
# `tmux attach` PTY, so multiple browser tabs viewing the same session get
# independent attaches (no duplicated output). The tmux session itself survives
# detach and Rails restarts.
class TerminalChannel < ApplicationCable::Channel
  def subscribed
    @session = Session.find_by(id: params[:session_id])
    return reject unless @session&.alive?

    @token = SecureRandom.hex(16)
    stream_from stream_name
    start_pty
  end

  def unsubscribed
    stop_pty
  end

  def receive(data)
    case data["type"]
    when "input"
      write_input(data["data"].to_s)
    when "resize"
      resize(data["cols"].to_i, data["rows"].to_i)
    end
  end

  private

  def stream_name
    "terminal:#{@token}"
  end

  def start_pty
    @reader, @writer, @pid = PTY.spawn(*Tmux.attach_argv(@session.tmux_name))
    @reader.set_encoding(Encoding::BINARY)

    @reader_thread = Thread.new do
      Thread.current.abort_on_exception = false
      begin
        loop do
          chunk = @reader.readpartial(8192)
          ActionCable.server.broadcast(stream_name, data: Base64.strict_encode64(chunk))
        end
      rescue EOFError, Errno::EIO, IOError
        # pty closed: tmux detached or the session ended
      ensure
        ActionCable.server.broadcast(stream_name, type: "exit")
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

  def write_input(str)
    @writer&.write(str)
  rescue Errno::EIO, IOError
    # client gone
  end

  def resize(cols, rows)
    return unless @reader && cols.positive? && rows.positive?

    @reader.winsize = [rows, cols]
  rescue IOError, Errno::EIO
    # ignore: pty may have closed between messages
  end
end
