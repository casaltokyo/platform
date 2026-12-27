import { Controller } from '@hotwired/stimulus'

// Sends the pictures one by one: together they could be more than one request may hold, and each one
// appears as soon as it has arrived.
export default class extends Controller {
  static targets = ['button', 'failure', 'field', 'progress', 'refused']
  static values = { progressText: String }

  #leaving

  connect () {
    this.#leaving = new AbortController()
  }

  disconnect () {
    this.#leaving.abort()
  }

  async send () {
    const pictures = [...this.fieldTarget.files]
    const body = new FormData(this.element)
    this.refusedTarget.replaceChildren()
    this.buttonTarget.disabled = this.fieldTarget.disabled = true

    for (const [index, picture] of pictures.entries()) {
      this.progressTarget.textContent = this.progressTextValue.replace('%1', index + 1).replace('%2', pictures.length)
      body.set(this.fieldTarget.name, picture)
      if (!await this.#sendOne(body)) this.#sayFailed(picture)
      if (this.#leaving.signal.aborted) return
    }

    this.progressTarget.textContent = ''
    this.buttonTarget.disabled = this.fieldTarget.disabled = false
    this.fieldTarget.value = ''
  }

  async #sendOne (body) {
    try {
      const response = await fetch(this.element.action, { method: 'POST', body, headers: { Accept: 'text/vnd.turbo-stream.html' }, signal: this.#leaving.signal })
      if (!response.ok || response.redirected) return false

      window.Turbo.renderStreamMessage(await response.text())
      return true
    } catch (error) {
      // What the browser throws without a connection, or when the page is left.
      if (error instanceof TypeError || error.name === 'AbortError') return false
      throw error
    }
  }

  #sayFailed (picture) {
    const line = this.failureTarget.content.cloneNode(true)
    line.querySelector('strong').textContent = picture.name
    this.refusedTarget.append(line)
  }
}
