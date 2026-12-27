import { Controller } from '@hotwired/stimulus'

const EVERY = 3000

export default class extends Controller {
  static values = { url: String }

  #timer

  connect () {
    this.#wait()
  }

  disconnect () {
    clearTimeout(this.#timer)
  }

  async #ask () {
    if (!document.hidden) {
      const response = await fetch(this.urlValue, { headers: { Accept: 'text/vnd.turbo-stream.html' } }).catch(() => null)
      // Signed out meanwhile, or the record is gone.
      if (response?.redirected || (response?.status >= 400 && response.status < 500)) return
      if (response?.status === 200 && this.element.isConnected) window.Turbo.renderStreamMessage(await response.text().catch(() => ''))
    }

    if (this.element.isConnected) this.#wait()
  }

  #wait () {
    this.#timer = setTimeout(() => this.#ask(), EVERY)
  }
}
