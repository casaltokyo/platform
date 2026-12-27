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
      // Signed out meanwhile: the answer is the form for signing in.
      if (response?.redirected) return
      if (response?.status === 200) window.Turbo.renderStreamMessage(await response.text().catch(() => ''))
    }

    if (this.element.isConnected) this.#wait()
  }

  #wait () {
    this.#timer = setTimeout(() => this.#ask(), EVERY)
  }
}
