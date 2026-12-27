import { Controller } from '@hotwired/stimulus'

// Says that a form did not leave, which Turbo leaves unsaid. What was written stays in it.
export default class extends Controller {
  static targets = ['message']

  say () {
    this.messageTarget.hidden = false
  }

  clear () {
    this.messageTarget.hidden = true
  }
}
