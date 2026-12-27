import { Controller } from '@hotwired/stimulus'

// Hands a picture to the applications of the phone, one of which saves it among the photos. A download would
// leave it among the files, where the social networks do not look.
export default class extends Controller {
  static targets = ['button']
  static values = { filename: String, url: String }

  #file

  // The picture is here before the click, because a phone shares only at once.
  async connect () {
    if (!navigator.canShare) return

    const response = await fetch(this.urlValue).catch(() => null)
    if (response?.headers.get('Content-Type') !== 'image/jpeg') return

    this.#file = new File([await response.blob()], this.filenameValue, { type: 'image/jpeg' })
    this.buttonTarget.hidden = !navigator.canShare({ files: [this.#file] })
  }

  // Closing the window of the phone without choosing anything is no error.
  async share () {
    await navigator.share({ files: [this.#file] }).catch(error => { if (error.name !== 'AbortError') throw error })
  }
}
