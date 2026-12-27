import { Controller } from '@hotwired/stimulus'

// Copies what is in a field or a text, and says so.
export default class extends Controller {
  static targets = ['button', 'done', 'source', 'words']

  connect () {
    this.buttonTarget.hidden = !navigator.clipboard
  }

  select () {
    this.sourceTarget.select()
  }

  async copy () {
    await navigator.clipboard.writeText(this.sourceTarget.value ?? this.sourceTarget.textContent.trim())
    this.doneTarget.replaceChildren(this.wordsTarget.content.cloneNode(true))
  }
}
