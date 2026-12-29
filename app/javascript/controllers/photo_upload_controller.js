import { Controller } from '@hotwired/stimulus'

const STREAM = 'text/vnd.turbo-stream.html'

// Sends the pictures one by one: together they could be more than one request may hold, and each one
// appears as soon as it has arrived.
export default class extends Controller {
  static targets = ['button', 'failure', 'field', 'progress', 'refused']
  static values = { progressText: String }

  // Closing the tab would lose the pictures that were not sent yet.
  #warn = event => event.preventDefault()
  #refused

  async send () {
    const pictures = [...this.fieldTarget.files]
    const body = new FormData(this.element)
    this.#refused = this.refusedTarget
    this.#refused.replaceChildren()
    this.#busy(true)

    try {
      for (const [index, picture] of pictures.entries()) {
        this.progressTarget.textContent = this.progressTextValue.replace('%1', index + 1).replace('%2', pictures.length)
        body.set(this.fieldTarget.name, picture)
        const { answer, refusesAll } = await this.#answerTo(body)
        if (refusesAll) return this.#stop(answer, pictures.slice(index))
        this.#show(answer, picture)
      }
    } finally {
      this.progressTarget.textContent = this.fieldTarget.value = ''
      this.#busy(false)
    }
  }

  #busy (busy) {
    this.element.ariaBusy = busy
    this.buttonTarget.disabled = this.fieldTarget.disabled = busy
    if (busy) window.addEventListener('beforeunload', this.#warn)
    else window.removeEventListener('beforeunload', this.#warn)
  }

  // Without an answer when the picture did not arrive.
  async #answerTo (body) {
    try {
      const response = await fetch(this.element.action, { method: 'POST', body, headers: { Accept: STREAM } })
      // An error is a page, and so is the form for signing in.
      if (!response.headers.get('Content-Type')?.startsWith(STREAM)) return {}
      return { answer: await response.text(), refusesAll: response.status === 403 }
    } catch (error) {
      // What the browser throws without a connection.
      if (error instanceof TypeError) return {}
      throw error
    }
  }

  // The answer leads to what whoever sends them has to do first, which nobody sees once the page is left.
  #stop (answer, unsent) {
    if (this.element.isConnected) window.Turbo.renderStreamMessage(answer)
    else unsent.forEach(picture => this.#show(null, picture))
  }

  #show (answer, picture) {
    // What was said before the page was left is not said again. What comes later goes along from page to
    // page, because somebody who goes on quickly would miss it.
    if (!this.element.isConnected && this.#refused === this.refusedTarget) {
      this.#refused = this.refusedTarget.cloneNode()
      this.#refused.removeAttribute('id')
    }
    if (!answer) this.#sayFailed(picture)
    if (this.element.isConnected) {
      if (answer) window.Turbo.renderStreamMessage(answer)
    } else {
      this.#showElsewhere(answer)
    }
  }

  // Turbo has gone to another page, which may be that of another album with a list of the same name.
  // Only what went wrong is shown there.
  #showElsewhere (answer) {
    const streams = new DOMParser().parseFromString(answer ?? '', 'text/html')
    streams.querySelectorAll('turbo-stream[target$=_refused] template').forEach(({ content }) => this.#refused.append(content))
    if (this.#refused.childElementCount === 0) return

    document.querySelector('main').prepend(this.#refused)
  }

  #sayFailed (picture) {
    const line = this.failureTarget.content.cloneNode(true)
    line.querySelector('strong').textContent = picture.name
    this.#refused.append(line)
  }
}
