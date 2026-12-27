import { Controller } from '@hotwired/stimulus'

// The menu of a narrow screen: a panel over the page.
export default class extends Controller {
  static targets = ['button', 'panel']

  open () {
    this.panelTarget.showModal()
  }

  close () {
    this.panelTarget.close()
  }

  // On a wide screen the panel is not displayed, and left open it would block the page.
  closeWhenWide () {
    if (this.buttonTarget.offsetParent === null) this.close()
  }
}
