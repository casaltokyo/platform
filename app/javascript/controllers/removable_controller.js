import { Controller } from '@hotwired/stimulus'

// Takes something out of a form, and puts it back as it was. Fields that are disabled are not sent.
export default class extends Controller {
  static targets = ['content', 'notice', 'undo']

  remove () {
    this.#change(true)
    this.undoTarget.focus()
  }

  restore () {
    this.#change(false)
  }

  #change (removed) {
    this.contentTarget.disabled = removed
    this.contentTarget.hidden = removed
    this.noticeTarget.hidden = !removed
    this.dispatch('change')
  }
}
