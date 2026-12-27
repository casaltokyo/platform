import { Controller } from '@hotwired/stimulus'

// Puts the player of another site in the place of its link, and only when somebody asks for it.
export default class extends Controller {
  static targets = ['link', 'player']

  play (event) {
    event.preventDefault()
    this.linkTarget.replaceWith(this.playerTarget.content.cloneNode(true))
  }
}
