import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Safety net for live pages: broadcast refreshes are fire-and-forget, so one
// lost to a dropped websocket or a subscribe race leaves the page stale
// forever. While this controller is attached, re-fetch + morph the page on an
// interval (browsers throttle it in background tabs, which is fine), and
// refresh immediately when the tab regains visibility. Remove the element
// (e.g. when the run finishes) to stop.
export default class extends Controller {
  static values = { interval: { type: Number, default: 3000 } }

  connect() {
    this.timer = setInterval(() => this.refresh(), this.intervalValue)
    this.onVisible = () => { if (!document.hidden) this.refresh() }
    document.addEventListener("visibilitychange", this.onVisible)
  }

  disconnect() {
    clearInterval(this.timer)
    document.removeEventListener("visibilitychange", this.onVisible)
  }

  refresh() {
    Turbo.session.refresh(document.baseURI)
  }
}
