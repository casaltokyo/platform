import { Controller } from '@hotwired/stimulus'

// A form field that holds photos in order. The window to choose them comes from the server, and each
// photo there brings the piece of the form that stands for it when it is chosen.
export default class extends Controller {
  static targets = ['choices', 'count', 'item', 'list', 'opener', 'option', 'template', 'window']
  static values = { choicesUrl: String, multiple: Boolean, name: String }

  // Not with loading="lazy": such a frame ignores a click that comes right after it has loaded.
  open () {
    this.choicesTarget.src ??= this.choicesUrlValue
    this.windowTarget.showModal()
    this.refresh()
  }

  // The albums may have changed in another tab. The photos of an album stay as they are, because
  // some could be on their way.
  refresh () {
    const albums = new URL(this.choicesUrlValue, document.baseURI).href
    if (!document.hidden && this.windowTarget.open && this.choicesTarget.src === albums) this.choicesTarget.reload()
  }

  // Without the photos that are still on their way, the form would be saved with less than was chosen.
  hold (event) {
    if (!event.target.contains(this.element) || !this.element.querySelector('form[aria-busy=true]')) return

    event.preventDefault()
    this.open()
  }

  close () {
    this.windowTarget.close()
  }

  optionTargetConnected (option) {
    if (option.hasAttribute('data-photo-picker-new')) {
      option.removeAttribute('data-photo-picker-new')
      if (!this.#itemOf(option.value)) this.#add(option.value)
    }
    option.checked = Boolean(this.#itemOf(option.value))
  }

  choose ({ target: option }) {
    if (option.checked) {
      this.#add(option.value)
    } else {
      this.#itemOf(option.value).remove()
      this.#changed()
    }
  }

  remove ({ currentTarget }) {
    const item = this.#itemAround(currentTarget)
    const next = item.nextElementSibling ?? item.previousElementSibling
    item.remove()
    // Otherwise the focus would go back to the top of the page.
    const focused = next?.querySelector('[data-action="photo-picker#remove"]') ?? this.openerTarget
    focused.focus()
    this.#changed()
  }

  earlier ({ currentTarget }) {
    const item = this.#itemAround(currentTarget)
    item.previousElementSibling?.before(item)
    this.#moved(currentTarget)
  }

  later ({ currentTarget }) {
    const item = this.#itemAround(currentTarget)
    item.nextElementSibling?.after(item)
    this.#moved(currentTarget)
  }

  #moved (button) {
    button.focus()
    this.#changed()
  }

  #add (id) {
    const template = this.templateTargets.find(template => template.dataset.photoId === id)
    const item = template.content.cloneNode(true)
    item.querySelector('input').name = this.nameValue
    if (!this.multipleValue) this.listTarget.replaceChildren()
    this.listTarget.append(item)
    this.#changed()
  }

  #changed () {
    this.optionTargets.forEach(option => { option.checked = Boolean(this.#itemOf(option.value)) })
    this.countTarget.textContent = this.itemTargets.length
    this.dispatch('change')
  }

  #itemOf (id) {
    return this.itemTargets.find(item => item.dataset.photoId === id)
  }

  #itemAround (button) {
    return this.itemTargets.find(item => item.contains(button))
  }
}
