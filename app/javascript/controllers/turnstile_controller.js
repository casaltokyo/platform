import { Controller } from '@hotwired/stimulus'

const SCRIPT = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit'

let loading

function load () {
  loading ??= new Promise((resolve, reject) => {
    if (window.turnstile) return resolve(window.turnstile)

    const script = document.createElement('script')
    script.src = SCRIPT
    script.onload = () => resolve(window.turnstile)
    script.onerror = () => {
      script.remove()
      loading = undefined
      reject(new Error('Turnstile did not load'))
    }
    document.head.append(script)
  })
  return loading
}

// Lets Cloudflare check that a person sends the form. Nothing of Cloudflare is loaded until somebody uses the
// form, and whoever is quicker than the check waits for it.
export default class extends Controller {
  static targets = ['failure', 'widget']
  static values = { key: String, patience: { type: Number, default: 10000 } }

  #answered = false
  #asked = false
  #failed = false
  #held
  #interacting = false
  #timer
  #widget

  disconnect () {
    this.remove()
  }

  async ask () {
    if (!this.keyValue || this.#asked) return

    this.#asked = true
    this.#failed = false
    try {
      const turnstile = await load()
      // The page can have changed, or been stored by Turbo, while the script was on its way.
      if (this.#asked && this.element.isConnected) this.#widget = turnstile.render(this.widgetTarget, this.#options)
    } catch {
      this.#asked = false
      this.#fail()
    }
  }

  hold (event) {
    if (!this.keyValue || this.#answered) return

    event.preventDefault()
    this.#held = event.submitter
    this.ask()
    this.failureTarget.hidden = !this.#failed
    this.#wait()
  }

  // Cloudflare accepts each answer once, and a form that stays in the page can be sent again.
  renew () {
    if (!this.#widget) return

    this.#answered = false
    window.turnstile.reset(this.#widget)
  }

  remove () {
    this.#stopWaiting()
    if (this.#widget) window.turnstile.remove(this.#widget)
    this.#widget = undefined
    this.#held = undefined
    this.#asked = this.#answered = this.#failed = this.#interacting = false
    this.failureTarget.hidden = true
  }

  get #options () {
    return {
      sitekey: this.keyValue,
      appearance: 'interaction-only',
      size: 'flexible',
      theme: 'light',
      callback: () => this.#answer(),
      'before-interactive-callback': () => this.#interact(),
      'after-interactive-callback': () => this.#endInteraction(),
      'error-callback': () => this.#fail(),
      'expired-callback': () => { this.#answered = false },
      'unsupported-callback': () => this.#fail()
    }
  }

  #answer () {
    this.#stopWaiting()
    this.#answered = true
    this.#failed = this.#interacting = false
    this.failureTarget.hidden = true
    const held = this.#held
    this.#held = undefined
    if (held) this.element.requestSubmit(held)
  }

  // A person can need longer than that to solve what Cloudflare shows.
  #interact () {
    this.#interacting = true
    this.#failed = false
    this.failureTarget.hidden = true
    this.#stopWaiting()
  }

  #endInteraction () {
    this.#interacting = false
    if (this.#held) this.#wait()
  }

  // Where Cloudflare is blocked, a request can hang for minutes without an error.
  #wait () {
    this.#stopWaiting()
    if (!this.#interacting) this.#timer = setTimeout(() => this.#fail(), this.patienceValue)
  }

  #stopWaiting () {
    clearTimeout(this.#timer)
  }

  // Cloudflare tries again by itself, and then the form that waits is sent.
  #fail () {
    this.#failed = true
    this.#interacting = false
    if (this.#held) this.failureTarget.hidden = false
    return true
  }
}
