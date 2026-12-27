import { Controller } from '@hotwired/stimulus'

// A button that opens and closes the list next to it. The list shows itself from aria-expanded.
export default class extends Controller {
  static targets = ['button']
  static values = { open: Boolean }

  #hovering = false

  openValueChanged () {
    this.buttonTarget.setAttribute('aria-expanded', this.openValue)
  }

  // A mouse has opened the list before it clicks, and that click must not close it.
  toggle () {
    this.openValue = this.#hovering || !this.openValue
  }

  close () {
    this.openValue = false
  }

  closeOutside ({ target }) {
    if (!this.element.contains(target)) this.close()
  }

  // Safari does not focus a link that is touched. It can focus the panel around it instead, and
  // closing the list then would take the link away before its click.
  closeUnfocused ({ relatedTarget: focused }) {
    if (focused && !this.element.contains(focused) && !focused.contains(this.element)) this.close()
  }

  // Escape closes one thing at a time: first the list, then the panel it is in.
  dismiss (event) {
    if (!this.openValue) return

    event.preventDefault()
    this.close()
    if (this.element.contains(document.activeElement)) this.buttonTarget.focus()
  }

  // A finger also sends these two, right before its click.
  enter ({ pointerType }) {
    if (pointerType !== 'mouse') return

    this.#hovering = true
    this.openValue = true
  }

  leave ({ pointerType }) {
    if (pointerType !== 'mouse') return

    this.#hovering = false
    this.close()
  }
}
