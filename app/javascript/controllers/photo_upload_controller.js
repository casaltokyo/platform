import { Controller } from '@hotwired/stimulus'

// Sends the pictures one by one: together they could be more than one request may hold, and each one
// appears as soon as it has arrived.
export default class extends Controller {
  static targets = ['button', 'failure', 'field', 'progress', 'refused']
  static values = { progressText: String }

  // Closing the tab would lose the pictures that were not sent yet.
  #warn = event => event.preventDefault()

  async send () {
    window.addEventListener('beforeunload', this.#warn)
    const pictures = [...this.fieldTarget.files]
    const body = new FormData(this.element)
    this.refusedTarget.replaceChildren()
    this.buttonTarget.disabled = this.fieldTarget.disabled = true

    for (const [index, picture] of pictures.entries()) {
      this.progressTarget.textContent = this.progressTextValue.replace('%1', index + 1).replace('%2', pictures.length)
      body.set(this.fieldTarget.name, picture)
      const answer = await this.#answerTo(body)
      // Turbo may have gone to another page. The rest is still sent, but nothing here is seen, and the
      // answer could land in the list of another album.
      if (!this.element.isConnected) continue
      if (answer) window.Turbo.renderStreamMessage(answer)
      else this.#sayFailed(picture)
    }

    this.progressTarget.textContent = ''
    this.buttonTarget.disabled = this.fieldTarget.disabled = false
    this.fieldTarget.value = ''
    window.removeEventListener('beforeunload', this.#warn)
  }

  // Null when the picture did not arrive.
  async #answerTo (body) {
    try {
      const response = await fetch(this.element.action, { method: 'POST', body, headers: { Accept: 'text/vnd.turbo-stream.html' } })
      return response.ok ? await response.text() : null
    } catch (error) {
      // What the browser throws without a connection.
      if (error instanceof TypeError) return null
      throw error
    }
  }

  #sayFailed (picture) {
    const line = this.failureTarget.content.cloneNode(true)
    line.querySelector('strong').textContent = picture.name
    this.refusedTarget.append(line)
  }
}
