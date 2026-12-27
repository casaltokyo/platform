import { Controller } from '@hotwired/stimulus'

const EVERY = 3000
// An address has a limit. The next time come the ones after these, because some may never be ready.
const AT_ONCE = 50

export default class extends Controller {
  static targets = ['waiting']
  static values = { url: String }

  #from = 0
  #timer

  waitingTargetConnected () {
    this.#timer ??= setTimeout(() => this.#ask(), EVERY)
  }

  disconnect () {
    clearTimeout(this.#timer)
    this.#timer = null
  }

  async #ask () {
    const waiting = [...new Set(this.waitingTargets.map(photo => photo.dataset.photo))]
    if (this.#from >= waiting.length) this.#from = 0
    const ids = waiting.slice(this.#from, this.#from + AT_ONCE).map(id => ['ids[]', id])
    this.#from += AT_ONCE
    if (!document.hidden && ids.length > 0) {
      const response = await fetch(`${this.urlValue}?${new URLSearchParams(ids)}`, { headers: { Accept: 'text/vnd.turbo-stream.html' } }).catch(() => null)
      // Signed out meanwhile: the answer is the form for signing in.
      if (response?.redirected) return
      if (response?.ok) window.Turbo.renderStreamMessage(await response.text().catch(() => ''))
    }

    this.#timer = this.element.isConnected && this.hasWaitingTarget ? setTimeout(() => this.#ask(), EVERY) : null
  }
}
