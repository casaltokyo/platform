import { Controller } from '@hotwired/stimulus'
import { Turbo } from '@hotwired/turbo-rails'

// The order of the blocks in the page is the order in which their fields are sent. A block can hold
// lists of others, and each list says which kinds may be in it.
export default class extends Controller {
  static targets = ['block', 'list', 'mark']

  #adding = Promise.resolve()
  #dragged
  #line
  #pointer
  #scroll
  #start

  disconnect () {
    this.release()
  }

  blockTargetConnected () {
    this.announce()
  }

  // One after the other, in the order of the clicks.
  add ({ params: { url } }) {
    this.#adding = this.#adding.then(() => this.#fetch(url))
  }

  moveUp ({ currentTarget: button }) {
    const block = this.#blockAround(button)
    const previous = block.previousElementSibling
    if (previous) return this.#move(block, button, () => previous.before(block))

    const { outer, lists, place } = this.#around(block)
    if (!outer) return
    this.#move(block, button, () => place > 0 ? lists[place - 1].append(block) : outer.before(block))
  }

  moveDown ({ currentTarget: button }) {
    const block = this.#blockAround(button)
    const next = block.nextElementSibling
    if (next) return this.#move(block, button, () => next.after(block))

    const { outer, lists, place } = this.#around(block)
    if (!outer) return
    this.#move(block, button, () => place < lists.length - 1 ? lists[place + 1].prepend(block) : outer.after(block))
  }

  grab (event) {
    if (event.button !== 0 || this.#dragged) return

    event.preventDefault()
    event.currentTarget.setPointerCapture(event.pointerId)
    this.#dragged = this.#blockAround(event.currentTarget)
    this.#line = this.markTarget.content.firstElementChild.cloneNode(true)
    this.#pointer = this.#start = event
    this.#scrollNearEdges()
  }

  drag (event) {
    if (!this.#dragged) return

    this.#pointer = event
    this.#showPlace()
  }

  // The block moves only now: an editor of text that moves starts again.
  drop ({ currentTarget: handle }) {
    if (this.#dragged && this.#line.isConnected) {
      const [block, line] = [this.#dragged, this.#line]
      this.#move(block, handle, () => line.before(block))
    }
    this.release()
  }

  release () {
    cancelAnimationFrame(this.#scroll)
    this.#line?.remove()
    this.#dragged = null
  }

  announce () {
    this.dispatch('change')
  }

  async #fetch (url) {
    const response = await fetch(url, { headers: { Accept: 'text/vnd.turbo-stream.html' } }).catch(() => null)
    const stream = response?.ok && !response.redirected && await response.text().catch(() => null)
    if (!stream) return this.dispatch('failed')

    // An empty block that arrives while the text is published would count as a change that is not saved.
    if (!this.element.closest('[inert]')) Turbo.renderStreamMessage(stream)
  }

  #move (block, button, place) {
    place()
    button.focus()
    block.scrollIntoView({ block: 'nearest' })
    this.announce()
  }

  #showPlace () {
    const { clientX: x, clientY: y } = this.#pointer
    const list = this.#listAt(document.elementFromPoint(x, y))
    // Let go there, it stays where it was.
    if (!list) return this.#line.remove()

    const others = this.blockTargets.filter(block => block.parentElement === list && block !== this.#dragged)
    const next = others.find(block => {
      const { top, height } = block.getBoundingClientRect()
      return y < top + height / 2
    })
    const before = next ?? null
    if (this.#line.parentElement !== list || this.#line.nextElementSibling !== before) list.insertBefore(this.#line, before)
  }

  // The innermost one that may have this kind of block.
  #listAt (element) {
    return this.listTargets.findLast(list =>
      list.contains(element) && !this.#dragged.contains(list) && list.dataset.holds.split(' ').includes(this.#dragged.dataset.kind))
  }

  // The rest of a long page comes by itself while the pointer waits at the top or at the bottom. Not for
  // one that began there, and goes the other way.
  #scrollNearEdges () {
    const edge = 90
    const { clientY: y } = this.#pointer
    const speed = y < Math.min(edge, this.#start.clientY) ? -10 : y > Math.max(window.innerHeight - edge, this.#start.clientY) ? 10 : 0
    if (speed) {
      window.scrollBy(0, speed)
      this.#showPlace()
    }
    this.#scroll = requestAnimationFrame(() => this.#scrollNearEdges())
  }

  #blockAround (element) {
    return this.blockTargets.findLast(block => block.contains(element))
  }

  // The block that holds this one, its lists that can be seen, and which of them this one is in.
  #around (block) {
    const outer = this.#blockAround(block.parentElement)
    const lists = this.listTargets.filter(list => this.#blockAround(list) === outer && list.checkVisibility())
    return { outer, lists, place: lists.indexOf(block.parentElement) }
  }
}
