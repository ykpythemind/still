import { Controller } from "@hotwired/stimulus"
import consumer from "channels/consumer"

// Connects a single tmux-backed session to an xterm.js terminal over ActionCable.
//
// xterm is imported dynamically (not at module load) so this controller — which
// Stimulus eager-loads on every page — does not hard-depend on the vendored
// xterm assets. Pages stay functional before the one-time `vendor xterm` setup;
// only an open terminal needs the library.
export default class extends Controller {
  static values = { sessionId: Number }
  static targets = ["terminal", "status"]

  async connect() {
    let Terminal, FitAddon
    try {
      ;({ Terminal } = await import("@xterm/xterm"))
      ;({ FitAddon } = await import("@xterm/addon-fit"))
    } catch (_e) {
      this.setStatus("xterm not vendored yet — run the setup step in README")
      return
    }
    if (this.disconnected) return // disconnect() ran while importing

    this.term = new Terminal({
      cursorBlink: true,
      fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
      fontSize: 13,
      convertEol: false,
      scrollback: 5000,
    })
    this.fitAddon = new FitAddon()
    this.term.loadAddon(this.fitAddon)
    this.term.open(this.terminalTarget)
    this.fit()

    this.subscription = consumer.subscriptions.create(
      { channel: "TerminalChannel", session_id: this.sessionIdValue },
      {
        connected: () => { this.setStatus("connected"); this.sendResize() },
        disconnected: () => this.setStatus("disconnected"),
        rejected: () => this.setStatus("rejected — session not running"),
        received: (data) => this.onReceived(data),
      }
    )

    this.dataDisposable = this.term.onData((d) => this.subscription.perform("input", { data: d }))
    this.resizeDisposable = this.term.onResize(({ cols, rows }) =>
      this.subscription.perform("resize", { cols, rows }))

    this.onWindowResize = () => this.fit()
    window.addEventListener("resize", this.onWindowResize)
    this.term.focus()
  }

  disconnect() {
    this.disconnected = true
    if (this.onWindowResize) window.removeEventListener("resize", this.onWindowResize)
    this.dataDisposable?.dispose()
    this.resizeDisposable?.dispose()
    this.subscription?.unsubscribe()
    this.term?.dispose()
  }

  onReceived(data) {
    if (data.type === "exit") { this.setStatus("session ended"); return }
    if (data.data == null) return
    const bytes = Uint8Array.from(atob(data.data), (c) => c.charCodeAt(0))
    this.term.write(bytes)
  }

  sendResize() {
    this.subscription?.perform("resize", { cols: this.term.cols, rows: this.term.rows })
  }

  fit() {
    try { this.fitAddon.fit() } catch (_e) { /* container not measurable yet */ }
  }

  setStatus(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }
}
