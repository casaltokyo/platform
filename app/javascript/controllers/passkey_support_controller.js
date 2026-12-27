import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  connect () {
    if (window.PublicKeyCredential?.parseCreationOptionsFromJSON) this.element.value = '1'
  }
}
