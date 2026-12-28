import { Controller } from '@hotwired/stimulus'
import { Turbo } from '@hotwired/turbo-rails'
import { startEditor } from 'controllers/rich_text_controller'

// The last request of any form of the page. An answer also says how the text next to it is, so an older
// one may not come after a newer one.
let last = Promise.resolve()

let hiding

// One for all the requests until then.
function hidden () {
  if (document.hidden) return null

  hiding ??= new Promise(resolve => document.addEventListener('visibilitychange', resolve, { once: true })).then(() => { hiding = null })
  return hiding
}

// Saves a long form by itself some seconds after a change, one request at a time. A phone closes a tab
// without asking, so a warning alone would lose what was written.
//
// It sends its own requests: Turbo stops the one that is running when anything else is asked for.
export default class extends Controller {
  static targets = ['answer', 'context', 'failed', 'saving', 'seen', 'undone']
  static values = {
    confirm: String,
    delay: { type: Number, default: 2000 },
    retryDelay: { type: Number, default: 10000 },
    state: { type: String, default: 'idle' },
    // What an answer means when it is more than a failure, by its status.
    states: Object
  }

  #published
  #renewed
  #running
  #saved
  #timer
  #withoutEditor = false

  connect () {
    this.#saved = this.#content
  }

  disconnect () {
    clearTimeout(this.#timer)
  }

  stateValueChanged () {
    this.savingTarget.hidden = this.stateValue !== 'saving'
    this.failedTarget.hidden = this.stateValue !== 'failed'
    this.undoneTarget.hidden = this.stateValue !== 'undone'
    this.answerTarget.hidden = this.stateValue === 'saving'
  }

  // An editor writes its text in its own way when it starts, which is not a change of anybody.
  initialized () {
    if (this.stateValue !== 'idle' || this.#timer) return

    this.#saved = this.#content
  }

  change () {
    if (this.#changed) this.#saveIn(this.delayValue)
  }

  // Something else could not be done. The server says whether the session has ended.
  async ask () {
    if (!this.#running && !this.#changed) return this.#check('undone')

    if (await this.#save()) this.stateValue = 'undone'
  }

  // Whoever had to sign in in another tab comes back to this one, and is told that all is well again.
  saveWhenSeenOrHidden () {
    if (this.#changed) {
      if (document.hidden || this.stateValue === 'signedOut') this.#save()
    } else if (!document.hidden && this.stateValue === 'signedOut') {
      this.#check('idle', 'signedOut')
    }
  }

  // The button that saves needs no more than this. Any other waits until all is saved, and nothing can
  // be written from then on, because its answer is another page.
  async submit (event) {
    // A button outside the form can still be pressed while another one waits.
    if (this.element.inert) return event.preventDefault()

    const button = event.submitter
    if (!button?.hasAttribute('formaction')) {
      event.preventDefault()
      return this.#save()
    }

    if (!this.#running && !this.#changed && !this.#waitsForEditor) return

    event.preventDefault()
    this.element.inert = true
    await this.#editorStarted()
    const saved = await this.#saveAll()
    this.element.inert = false
    // An answer brings the buttons below the text again.
    if (saved) this.element.requestSubmit(this.#current(button))
  }

  // Not before: a question that is answered with no ends the submission without any event.
  start () {
    this.element.inert = true
  }

  finish ({ detail: { success, fetchResponse, formSubmission } }) {
    if (success) return

    this.element.inert = false
    const response = fetchResponse?.response
    this.#renewed = this.#renewToken(response) && !this.#renewed
    if (this.#renewed) return this.element.requestSubmit(formSubmission.submitter)

    // The text itself was saved before.
    this.#answered(response, 'undone')
  }

  // Another form of the page, such as the one that makes a copy or the text in the other language, works
  // with what is saved. One that is inside sends photos, and leaves the text alone.
  async saveBeforeOthers (event) {
    const { target: form, submitter } = event
    if (event.defaultPrevented || (form !== this.element && this.element.contains(form))) return
    if (form !== this.element && this.element.inert) return event.preventDefault()
    if (form === this.element || (!this.#running && !this.#changed)) return
    if (this.#stuck) return this.#askBeforePublishing(form, event)

    event.preventDefault()
    // The text in the other language may have asked, and was answered with a yes.
    const asked = form.inert
    form.inert = true
    const saved = await this.#saveAll()
    form.inert = saved && asked
    if (saved) form.requestSubmit(this.#current(submitter))
  }

  // Any other answer is a whole page, such as an error, and would take the place of the text.
  keepScreen (event) {
    const { fetchResponse } = event.detail
    if (event.target === this.element && !this.#isStream(fetchResponse.response) && !fetchResponse.redirected) event.preventDefault()
  }

  warn (event) {
    if (!this.#published?.inert && (this.#running || this.#changed)) event.preventDefault()
  }

  // One form after the other: each leaves again once it is saved, and the next one then has its turn.
  async saveBeforeLeaving (event) {
    if (event.defaultPrevented) return
    if (!this.#running && !this.#changed) return
    if (this.#stuck) {
      if (!this.#published?.inert && !window.confirm(this.confirmValue)) event.preventDefault()
      return
    }

    event.preventDefault()
    const { url } = event.detail
    if (await this.#save() || this.#published?.inert) Turbo.visit(url)
  }

  // A no once the other text is published would leave it waiting for its page. A button of the page that
  // publishes too, such as that of a phase, would send out what was saved before this.
  #askBeforePublishing (form, event) {
    const button = form.matches('[data-publishes]')
    if (!button && !form.matches('[data-controller~=autosave]')) return
    // The text in the other language has asked already.
    const asked = button && form.inert
    if (!asked && !window.confirm(this.confirmValue)) return event.preventDefault()

    this.#published = form
    if (!button || asked) return

    form.inert = true
    form.addEventListener('turbo:submit-end', ({ detail }) => { form.inert = detail.success }, { once: true })
  }

  #current (button) {
    return !button || button.isConnected ? button : document.getElementById(button.id)
  }

  // False when something could not be saved.
  async #saveAll () {
    while (this.#running || this.#changed) {
      if (!await this.#save()) return false
    }
    return true
  }

  #saveIn (delay) {
    if (this.stateValue === 'conflict' || !this.element.isConnected) return

    clearTimeout(this.#timer)
    this.#timer = setTimeout(() => {
      this.#timer = null
      if (this.#changed) this.#save()
    }, delay)
  }

  #save () {
    if (this.stateValue === 'conflict') return false

    clearTimeout(this.#timer)
    this.#timer = null
    this.#running ??= this.#inTurn(() => this.#send()).finally(() => { this.#running = null })
    return this.#running
  }

  // A tab that is left may be closed, and has no time to wait.
  #inTurn (send) {
    const sent = Promise.race([last, hidden()]).then(send)
    last = sent.catch(() => {})
    return sent
  }

  // Writes nothing: a copy of the other text that nobody has touched is no text yet.
  async #check (state, failure = state) {
    const response = await this.#inTurn(() => this.#request('_method=patch&unchanged=1'))
    // A save that began meanwhile says how things are.
    if (this.#running) return

    if (response?.ok) this.stateValue = state
    else this.#answered(response, failure)
  }

  async #send () {
    this.stateValue = 'saving'
    await this.#editorStarted()
    const sent = this.#content
    const saved = this.#answered(await this.#request(sent))
    // After a failure nobody knows which text is stored.
    this.#saved = saved ? sent : null
    if (saved && this.#changed) this.#saveIn(this.delayValue)
    return saved
  }

  // An editor that has not started gives the form no text, and the server refuses a form without it. One
  // that cannot be loaded is not waited for again: the server then says what can be done without.
  async #editorStarted () {
    if (!this.#waitsForEditor) return

    await startEditor().catch(() => { this.#withoutEditor = true })
    await this.#painted()
  }

  // Nothing when the connection fails, also in the middle of the answer.
  async #request (content, again = true) {
    const context = new URLSearchParams(this.contextTargets.map(field => [field.name, field.value]))
    const body = `${content}&${context}`
    const response = await fetch(this.element.action, {
      body,
      headers: { Accept: 'text/vnd.turbo-stream.html', 'Content-Type': 'application/x-www-form-urlencoded', 'X-CSRF-Token': this.#token?.content },
      // Goes on when the tab is closed. The browser refuses it for more than 64 KiB.
      keepalive: document.hidden && body.length < 60000,
      method: 'POST'
    }).catch(() => null)

    if (this.#renewToken(response) && again) return this.#request(content, false)

    if (!response || !this.#isStream(response)) return response

    const stream = await response.text().catch(() => null)
    if (stream) Turbo.renderStreamMessage(stream)
    await this.#painted()
    return stream && response
  }

  // Turbo puts what a stream brings in the page with the next frame, which a tab in the background has not.
  #painted () {
    return new Promise(resolve => document.hidden ? setTimeout(resolve) : requestAnimationFrame(() => setTimeout(resolve)))
  }

  // Refused with a sentence of its own, such as a title that is missing, the text was saved all the same.
  #answered (response, failure = 'failed') {
    const mark = response?.headers.get('Text-Mark')
    if (mark) {
      this.seenTarget.value = mark
      this.stateValue = 'saved'
      return true
    }

    this.stateValue = this.statesValue[response?.status] ?? failure
    if (this.stateValue === 'failed') this.#saveIn(this.retryDelayValue)
    return false
  }

  // Whoever signs in again in another tab has a new token.
  #renewToken (response) {
    const token = response?.headers.get('X-CSRF-Token')
    if (token) this.#token.content = token
    return token
  }

  // Without what a save changes.
  get #content () {
    const fields = new FormData(this.element)
    this.contextTargets.forEach(field => fields.delete(field.name))
    fields.delete('authenticity_token')
    return new URLSearchParams(fields).toString()
  }

  get #changed () {
    return this.#content !== this.#saved
  }

  get #stuck () {
    return ['conflict', 'failed', 'signedOut'].includes(this.stateValue)
  }

  // The tests of the application have none.
  get #token () {
    return document.querySelector('meta[name="csrf-token"]')
  }

  get #waitsForEditor () {
    return !this.#withoutEditor && this.element.querySelector('lexxy-editor:not(:defined)') !== null
  }

  #isStream (response) {
    return response.headers.get('Content-Type')?.startsWith('text/vnd.turbo-stream.html')
  }
}
