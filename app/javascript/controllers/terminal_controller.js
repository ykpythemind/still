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

    this.subscription = consumer.subscriptions.create(
      { channel: "TerminalChannel", session_id: this.sessionIdValue },
      {
        connected: () => { this.setStatus("connected"); this.fit() },
        disconnected: () => this.setStatus("disconnected"),
        rejected: () => this.setStatus("rejected — session not running"),
        received: (data) => this.onReceived(data),
      }
    )

    this.dataDisposable = this.term.onData((d) => this.subscription?.perform("input", { data: d }))

    // Fit only after the element is laid out and the renderer has produced its
    // dimensions — fitting a 0-size / unrendered terminal crashes xterm's
    // Viewport ("reading 'dimensions'"). A ResizeObserver re-fits on changes.
    this.resizeObserver = new ResizeObserver(() => this.fit())
    this.resizeObserver.observe(this.terminalTarget)
    requestAnimationFrame(() => requestAnimationFrame(() => this.fit()))

    this.term.focus()
  }

  disconnect() {
    this.disconnected = true
    this.resizeObserver?.disconnect()
    this.dataDisposable?.dispose()
    this.subscription?.unsubscribe()
    this.term?.dispose()
  }

  onReceived(data) {
    if (data.type === "exit") { this.setStatus("session ended"); return }
    if (data.data == null) return
    const bytes = Uint8Array.from(atob(data.data), (c) => c.charCodeAt(0))
    this.term.write(bytes)
  }

  fit() {
    const el = this.terminalTarget
    if (!this.fitAddon || !el || el.clientWidth === 0 || el.clientHeight === 0) return
    try {
      this.fitAddon.fit()
      this.sendResize()
    } catch (_e) { /* renderer not ready yet */ }
  }

  sendResize() {
    if (!this.subscription || !this.term) return
    this.subscription.perform("resize", { cols: this.term.cols, rows: this.term.rows })
  }

  setStatus(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }
}
