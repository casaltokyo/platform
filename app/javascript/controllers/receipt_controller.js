import { Controller } from '@hotwired/stimulus'

// Puts what was read in a receipt into the fields that are still empty, and asks for the activities that
// are likely for its date. What somebody has written or chosen stays.
export default class extends Controller {
  static targets = ['answer', 'choice', 'date', 'input', 'replaced']
  static values = { url: String }

  #request

  disconnect () {
    this.#request?.abort()
  }

  answerTargetConnected ({ dataset }) {
    const read = JSON.parse(dataset.fields)
    const names = Object.keys(read)
    if (names.length === 0) return

    // Before the first is filled in, because the currency depends on its total.
    names.filter(name => this.#input(name) && this.#empty(name, read)).forEach(name => this.#fill(this.#input(name), read[name]))
    this.suggest()
  }

  // What was read in another photo, and nobody has touched, is not of this one.
  replacedTargetConnected () {
    const kept = this.#currencyOfTypedAmount
    this.inputTargets.filter(input => input.dataset.read && input !== kept).forEach(input => {
      if (input.type === 'checkbox') input.checked = false
      else input.value = ''
      delete input.dataset.read
    })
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
    if (input.type === 'checkbox') input.checked = value
    else input.value = value
    input.dataset.read = true
  }

  #empty (name, read) {
    const input = this.#input(name)
    if (input.type === 'checkbox') return !input.checked
    if (name === 'currency') return this.#currencyUnsaid
    // An amount says nothing next to the currency of another one.
    if (name === 'foreign_total' && !this.#currencyUnsaid && this.#input('currency').value.toUpperCase() !== read.currency) return false
    return input.value === ''
  }

  // Yen is what it says until somebody writes another one.
  get #currencyUnsaid () {
    return ['', 'JPY'].includes(this.#input('currency').value.toUpperCase()) && !this.#input('foreign_total').value
  }

  // Without it, an amount that somebody wrote would become yen.
  get #currencyOfTypedAmount () {
    const amount = this.#input('foreign_total')
    return amount?.value && !amount.dataset.read ? this.#input('currency') : null
  }

  #input (name) {
    return this.inputTargets.find(input => input.name === `expense[${name}]`)
  }

  get #chosen () {
    return this.choiceTargets.some(choice => choice.checked)
  }
}
