import { Controller } from '@hotwired/stimulus'

const JPEG = 'image/jpeg'

// Hands a picture to the applications of the phone, one of which saves it among the photos. A download would
// leave it among the files, where the social networks do not look.
export default class extends Controller {
  static targets = ['button']
  static values = { filename: String, url: String }

  #file
  #observer
  #request

  // The picture is here before the click, because a phone shares only at once. Making one takes the server a
  // moment, so only one that somebody gets to see is asked for.
  connect () {
    if (!navigator.canShare?.({ files: [new File([], this.filenameValue, { type: JPEG })] })) return

    this.#observer = new IntersectionObserver(entries => { if (entries.some(entry => entry.isIntersecting)) this.#fetch() })
    this.#observer.observe(this.element)
  }

  disconnect () {
    this.#observer?.disconnect()
  }

  // A page stays open for days on a phone, and somebody can refuse meanwhile.
  refresh () {
    if (document.hidden || !this.#observer) return

    this.buttonTarget.hidden = true
    this.#file = null
    this.#request = null
    this.#observer.observe(this.element)
  }

  // Closing the window of the phone without choosing anything is no error.
  async share () {
    await navigator.share({ files: [this.#file] }).catch(error => { if (error.name !== 'AbortError') throw error })
  }

  async #fetch () {
    this.#observer.disconnect()
    const request = this.#request = Symbol('request')
    const response = await fetch(this.urlValue).catch(() => null)
    if (response?.headers.get('Content-Type') !== JPEG) return

    const picture = await response.blob()
    // A slow answer from before a refusal would bring the picture back.
    if (request !== this.#request) return

    this.#file = new File([picture], this.filenameValue, { type: JPEG })
    this.buttonTarget.hidden = false
  }
}
