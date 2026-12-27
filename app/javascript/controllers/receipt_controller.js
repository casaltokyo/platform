import { Controller } from '@hotwired/stimulus'

// Puts what was read in a receipt into the fields that are still empty, and asks for the activities that
// are likely for its date. What somebody has written or chosen stays.
export default class extends Controller {
  static targets = ['answer', 'choice', 'date', 'input']
  static values = { url: String }

  #request

  disconnect () {
    this.#request?.abort()
  }

  answerTargetConnected ({ dataset }) {
    const fields = Object.entries(JSON.parse(dataset.fields))
    if (fields.length === 0) return

    fields.forEach(([name, value]) => this.#fill(this.inputTargets.find(input => input.name === `expense[${name}]`), value))
    this.suggest()
  }

  // Whoever changes a field has read it.
  confirm ({ target }) {
    delete target.dataset.read
  }

  setDate ({ params }) {
    this.dateTarget.value = params.date
    delete this.dateTarget.dataset.read
    this.suggest()
  }

  async suggest () {
    // The answer about an older date must not arrive last.
    this.#request?.abort()
    if (this.#chosen) return

    this.#request = new AbortController()
    const { signal } = this.#request
    // Not the whole form, which can hold a photo.
    const body = new FormData()
    const { elements } = this.element
    ;['expense[description]', 'expense[issued_on]'].forEach(name => body.set(name, elements[name].value))
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    const headers = { Accept: 'text/vnd.turbo-stream.html', 'X-CSRF-Token': token }
    const response = await fetch(this.urlValue, { body, headers, method: 'POST', signal }).catch(() => null)
    // Signing out leads to a page.
    if (!response?.ok || response.redirected) return

    const html = await response.text().catch(() => null)
    // Somebody can have chosen one meanwhile.
    if (!html || signal.aborted || this.#chosen) return

    window.Turbo.renderStreamMessage(html)
  }

  #fill (input, value) {
    if (!input) return
    if (input.type === 'checkbox') {
      input.checked = value
    } else if (input.value === this.#unknown(input)) {
      input.value = value
      input.dataset.read = true
    }
  }

  // The currency always has a value, which says nothing until somebody changes it.
  #unknown (input) {
    return input.name === 'expense[currency]' ? input.defaultValue : ''
  }

  get #chosen () {
    return this.choiceTargets.some(choice => choice.checked)
  }
}
