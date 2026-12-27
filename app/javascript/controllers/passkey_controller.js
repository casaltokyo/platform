import { Controller } from '@hotwired/stimulus'

// A challenge lasts 5 minutes, and the window of the browser that asks for the finger up to 2.
const REFRESH_AFTER = 2.5 * 60 * 1000

// Asks the browser for a passkey and submits its form with the answer. The challenge is in the page
// before the button is pressed, because Safari refuses a passkey when the page waits for the server
// after the press.
export default class extends Controller {
  static targets = ['answer', 'button', 'challengeToken', 'failure']
  static values = { request: Object, url: String }

  #timer
  #receivedAt
  #busy = false
  #leaving

  connect () {
    if (!window.PublicKeyCredential?.parseRequestOptionsFromJSON) return

    this.element.hidden = false
    this.#leaving = new AbortController()
    this.#receivedAt = Date.now()
    this.#timer = setInterval(() => this.refresh(), 5 * 1000)
  }

  disconnect () {
    clearInterval(this.#timer)
    // The next page cannot ask for a passkey while the window of this one is open.
    this.#leaving?.abort()
  }

  use () {
    return this.#submitAnswer(({ options }) => navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options), signal: this.#leaving.signal }))
  }

  create () {
    return this.#submitAnswer(({ options }) => navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(options), signal: this.#leaving.signal }))
  }

  // By the clock and not by a single timer, which stops while a phone sleeps.
  async refresh () {
    if (this.#busy || this.element.hidden || document.hidden || !this.#old) return

    // Off until the new challenge is here, because an old one is refused after the phone has asked for the finger.
    this.#busy = this.buttonTarget.disabled = true
    try {
      const askedAt = Date.now()
      const response = await fetch(this.urlValue, { headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(20 * 1000) })
      if (!this.element.isConnected) return
      // The session is closed or too old to add a passkey, and the page says what to do then.
      if (response.redirected || response.status === 403) return window.location.reload()
      if (!response.ok) throw new Error(`No new challenge: ${response.status}`)

      this.requestValue = await response.json()
      this.#receivedAt = askedAt
      this.buttonTarget.disabled = false
    } finally {
      this.#busy = false
    }
  }

  // Without an answer of the server the page stays, and the challenge may be used up.
  sent ({ detail }) {
    if (detail.fetchResponse) return

    this.#busy = false
    this.#receivedAt = 0
    this.failureTarget.hidden = false
    this.refresh()
  }

  get #old () {
    return Date.now() - this.#receivedAt >= REFRESH_AFTER
  }

  async #submitAnswer (ask) {
    // Pressed before the clock was looked at, as when a computer wakes up.
    if (this.#old) return this.refresh()

    this.failureTarget.hidden = true
    // Off also while the answer travels: a second passkey would come too late.
    this.#busy = this.buttonTarget.disabled = true
    const request = this.requestValue

    try {
      const credential = await ask(request)
      this.answerTarget.value = JSON.stringify(credential)
      this.challengeTokenTarget.value = request.challenge_token
      this.element.requestSubmit()
    } catch (error) {
      this.#busy = this.buttonTarget.disabled = false
      // What the browser throws when the person says no, or has no passkey here.
      if (!(error instanceof DOMException)) throw error
      if (!this.element.isConnected) return
      this.failureTarget.hidden = false
      this.refresh()
    }
  }
}
