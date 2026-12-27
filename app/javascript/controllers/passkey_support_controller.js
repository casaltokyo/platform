import { Controller } from '@hotwired/stimulus'

// Tells the server, in a hidden field, that this browser can make a passkey.
export default class extends Controller {
  connect () {
    if (window.PublicKeyCredential?.parseCreationOptionsFromJSON) this.element.value = '1'
  }
}
