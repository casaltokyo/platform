import { Controller } from '@hotwired/stimulus'

// Asks before another form of the page, or a button of it, publishes while this one has changes that nobody saved: what goes
// out is what is stored, and the page that follows no longer has them.
//
// It listens while the event is still on its way down, so that it asks before the texts save themselves
// and before Turbo sends the form.
export default class extends Controller {
  static values = {
    confirm: String,
    // A form that comes back refused holds changes from the start.
    refused: Boolean
  }

  #known

  connect () {
    this.#known = this.refusedValue ? null : this.#content
  }

  ask (event) {
    const publishes = [event.target, event.submitter].some(it => it?.matches('[data-publishes]'))
    if (!publishes || this.#content === this.#known) return

    if (!window.confirm(this.confirmValue)) {
      event.preventDefault()
      return event.stopPropagation()
    }

    // The same form is sent again once the texts are saved.
    this.#known = this.#content
  }

  get #content () {
    return new URLSearchParams(new FormData(this.element)).toString()
  }
}
