import { Controller } from '@hotwired/stimulus'

// The order of the blocks in the page is the order in which their fields are sent.
export default class extends Controller {
  static targets = ['block']

  blockTargetConnected () {
    this.announce()
  }

  moveUp (event) {
    this.#move(event, block => block.previousElementSibling, (block, other) => other.before(block))
  }

  moveDown (event) {
    this.#move(event, block => block.nextElementSibling, (block, other) => other.after(block))
  }

  announce () {
    this.dispatch('change')
  }

  #move ({ currentTarget: button }, neighbour, place) {
    const block = this.blockTargets.find(block => block.contains(button))
    const other = neighbour(block)
    if (!other) return

    place(block, other)
    button.focus()
    block.scrollIntoView({ block: 'nearest' })
    this.announce()
  }
}
