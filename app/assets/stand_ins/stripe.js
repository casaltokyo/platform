// Stands for the script of Stripe in development and in the tests of the browser, where nothing of Stripe is loaded.
// The number of the card says how it ends, as with the cards that Stripe gives for trying: 4242… pays, and
// 4000 0000 0000 9995 has no money. Whether it was paid is for the server to learn, as with Stripe.
(() => {
  const REFUSED = { 4000000000000002: 'generic_decline', 4000000000009995: 'insufficient_funds', 4000000000000069: 'expired_card', 4000000000000127: 'a_code_of_tomorrow' }
  const inputs = {}

  function create (kind, { placeholder = '' } = {}) {
    const listeners = {}
    return {
      destroy () {},
      mount (container) {
        if (kind === 'expressCheckout') return listeners.availablepaymentmethodschange?.({ paymentMethods: undefined })

        const input = inputs[kind] = document.createElement('input')
        Object.assign(input, { placeholder, inputMode: 'numeric', autocomplete: 'off', className: 'w-full outline-none' })
        input.setAttribute('aria-label', container.id)
        container.append(input)
      },
      on (event, handler) { listeners[event] = handler }
    }
  }

  window.Stripe = () => ({
    elements: () => ({ create, submit: async () => ({}) }),
    async confirmCardPayment () {
      const number = inputs.cardNumber.value.replace(/\D/g, '')
      if (number.length < 16) return { error: { code: 'incomplete_number' } }
      const refused = REFUSED[number]
      return refused ? { error: { code: 'card_declined', decline_code: refused, message: 'Your card was declined.' } } : { paymentIntent: { status: 'succeeded' } }
    },
    async confirmPayment ({ confirmParams }) {
      window.location.assign(`${confirmParams.return_url}&redirect_status=succeeded`)
      return new Promise(() => {})
    }
  })
})()
