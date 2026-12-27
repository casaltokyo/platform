import { Controller } from '@hotwired/stimulus'

// Sends a file as soon as it is chosen, and chooses it in the list of those that the site has. The
// server answers with its option, or with the reason why it is refused.
export default class extends Controller {
  static targets = ['busy', 'choice', 'error', 'file']
  static values = { failed: String, url: String }

  async send () {
    const [file] = this.fileTarget.files
    if (!file) return

    this.errorTarget.hidden = true
    this.#busy = true
    const response = await this.#post(file)
    const answer = await response?.text().catch(() => null)
    this.#busy = false
    this.fileTarget.value = ''
    if (response?.ok && answer) return this.#choose(answer)

    this.errorTarget.textContent = response?.status === 422 && answer ? answer : this.failedValue
    this.errorTarget.hidden = false
  }

  // Without the file that is on its way, the text would be published with less than was chosen.
  hold (event) {
    if (this.busyTarget.hidden || !event.target.contains(this.element)) return

    event.preventDefault()
    this.busyTarget.scrollIntoView({ block: 'center' })
  }

  #choose (option) {
    this.choiceTarget.insertAdjacentHTML('beforeend', option)
    this.choiceTarget.lastElementChild.selected = true
    this.dispatch('change')
  }

  #post (file) {
    const body = new FormData()
    body.append('file', file)
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    return fetch(this.urlValue, { body, headers: { Accept: 'text/html', 'X-CSRF-Token': token }, method: 'POST' }).catch(() => null)
  }

  set #busy (busy) {
    this.busyTarget.hidden = !busy
    this.fileTarget.disabled = busy
  }
}
