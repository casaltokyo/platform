import { Controller } from '@hotwired/stimulus'

function load (address) {
  return new Promise((resolve, reject) => {
    const script = document.createElement('script')
    script.src = address
    script.onload = () => resolve(window.Stripe)
    script.onerror = () => reject(new Error('Stripe did not load'))
    document.head.append(script)
  })
}

// Pays with a card, Apple Pay, Google Pay or PayPay. The number of the card goes from the fields of Stripe to
// Stripe, and never comes here. Each try asks the server first, with the form, and what Stripe answers here
// confirms nothing: it tells the server itself.
export default class extends Controller {
  static targets = ['busy', 'button', 'cvc', 'expiry', 'number', 'problem', 'wallet', 'walletButtons', 'wallets']
  static values = { accepts: Array, amount: Number, key: String, language: String, placeholders: Object, script: String, texts: Object }

  #busy = false
  #card
  #done
  #elements
  #stripe
  #walletEvent

  async connect () {
    try {
      const Stripe = await load(this.scriptValue)
      if (!this.element.isConnected) return

      this.#stripe = Stripe(this.keyValue, { locale: this.languageValue })
      if (this.hasNumberTarget) {
        this.#showCard()
        this.#showWallets()
      }
      this.#enableButtons()
      this.dispatch('ready')
    } catch {
      this.#say(this.textsValue.general)
    }
  }

  disconnect () {
    this.#card?.destroy()
  }

  // Comes after the check for persons, which holds the form back until it has an answer.
  async pay (event) {
    if (event.defaultPrevented) return

    event.preventDefault()
    const way = event.submitter?.value
    if (!way || !this.#stripe || this.#busy) return

    const walletEvent = this.#walletEvent
    // The sheet of the wallet was closed while the check for persons still held the form back.
    if (this.#ofWallet(way) && !walletEvent) return

    this.#walletEvent = undefined
    // Before the buttons are disabled: the one that was pressed would be missing.
    const form = new FormData(this.element, event.submitter)
    this.#disableButtons()
    let problem
    try {
      problem = await this.#try(way, form)
    } catch {
      problem = this.textsValue.general
    }
    if (!problem) return window.location.assign(this.#done)

    walletEvent?.paymentFailed({ reason: 'fail' })
    this.#say(problem)
    this.#enableButtons()
  }

  // A browser can bring this page back as it was left, with its buttons disabled, from PayPay or from the bank.
  reload (event) {
    if (event.persisted) window.location.reload()
  }

  // What went wrong, in the words of the page, or nothing.
  async #try (way, form) {
    if (this.#ofWallet(way)) {
      const { error } = await this.#elements.submit()
      if (error) return this.#words(error)
    }

    const answer = await this.#ask(form)
    if (answer.problem) return answer.problem

    this.#done = answer.done_url
    if (answer.paid) return

    const { error } = await this.#confirm(way, answer)
    // Paid already, in another window or a moment ago.
    if (error && !['succeeded', 'processing'].includes(error.payment_intent?.status)) return this.#words(error)
  }

  async #ask (form) {
    try {
      const response = await fetch(this.element.action, { method: 'POST', body: form, headers: { Accept: 'application/json' } })
      return await response.json()
    } finally {
      this.dispatch('tried')
    }
  }

  #confirm (way, { client_secret: clientSecret, return_url: returnUrl }) {
    const confirmParams = { return_url: returnUrl }
    if (way === 'card') return this.#stripe.confirmCardPayment(clientSecret, { payment_method: { card: this.#card }, return_url: returnUrl })
    if (way === 'paypay') return this.#stripe.confirmPayment({ clientSecret, confirmParams: { ...confirmParams, payment_method_data: { type: 'paypay' } } })
    return this.#stripe.confirmPayment({ elements: this.#elements, clientSecret, confirmParams, redirect: 'if_required' })
  }

  #showCard () {
    const fields = this.#stripe.elements({ locale: this.languageValue })
    const style = { base: { color: '#000000', fontSize: '16px', '::placeholder': { color: '#595959' } }, invalid: { color: '#9f0712' } }
    this.#card = fields.create('cardNumber', { style, disableLink: true, placeholder: '' })
    this.#card.mount(this.numberTarget)
    fields.create('cardExpiry', { style, placeholder: this.placeholdersValue.expiry }).mount(this.expiryTarget)
    fields.create('cardCvc', { style, placeholder: '' }).mount(this.cvcTarget)
  }

  // Each device shows its own, or none.
  #showWallets () {
    this.#elements = this.#stripe.elements({ mode: 'payment', amount: this.amountValue, currency: 'jpy', locale: this.languageValue, allowedPaymentMethodTypes: this.acceptsValue })
    const buttons = this.#elements.create('expressCheckout', {
      // The words above them say that it is an order and what it costs. No button of a wallet can say that.
      buttonType: { applePay: 'plain', googlePay: 'plain' },
      paymentMethods: { amazonPay: 'never', klarna: 'never', link: 'never', paypal: 'never' }
    })
    buttons.on('availablepaymentmethodschange', ({ paymentMethods }) => { this.walletsTarget.hidden = !paymentMethods })
    buttons.on('cancel', () => { this.#walletEvent = undefined })
    buttons.on('confirm', event => {
      if (this.#busy) return event.paymentFailed({ reason: 'fail' })

      this.#walletEvent = event
      this.walletTarget.value = event.expressPaymentType
      this.element.requestSubmit(this.walletTarget)
    })
    buttons.mount(this.walletButtonsTarget)
  }

  #ofWallet (way) {
    return !['card', 'paypay'].includes(way)
  }

  #words (error) {
    return this.textsValue[error.decline_code] ?? this.textsValue[error.code] ?? this.textsValue.general
  }

  #say (problem) {
    this.problemTarget.textContent = problem
    this.problemTarget.hidden = false
    this.problemTarget.scrollIntoView({ block: 'center' })
  }

  #disableButtons () {
    this.#busy = true
    this.problemTarget.hidden = true
    this.busyTarget.hidden = false
    this.buttonTargets.forEach(button => { button.disabled = true })
  }

  #enableButtons () {
    this.#busy = false
    this.busyTarget.hidden = true
    this.buttonTargets.forEach(button => { button.disabled = false })
  }
}
