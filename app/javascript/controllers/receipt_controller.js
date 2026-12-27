import { Controller } from '@hotwired/stimulus'

// Puts what was read in a receipt into the fields that are still empty, and asks for the activities that
// are likely for its date. What somebody has written or chosen stays.
export default class extends Controller {
  static targets = ['answer', 'choice', 'date', 'input']
  static values = { url: String }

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
    if (this.#chosen) return

    const body = new FormData(this.element)
    body.delete('_method')
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    const headers = { Accept: 'text/vnd.turbo-stream.html', 'X-CSRF-Token': token }
    const response = await fetch(this.urlValue, { body, headers, method: 'POST' }).catch(() => null)
    // Somebody can have chosen one meanwhile, and signing out leads to a page.
    if (!response?.ok || response.redirected || this.#chosen) return

    window.Turbo.renderStreamMessage(await response.text())
  }

  #fill (input, value) {
    if (!input) return
    if (input.type === 'checkbox') {
      input.checked = value
    } else if (input.value === '' || input.name === 'expense[currency]') {
      input.value = value
      input.dataset.read = true
    }
  }

  get #chosen () {
    return this.choiceTargets.some(choice => choice.checked)
  }
}
