import { Controller } from '@hotwired/stimulus'

let editor

// Fails when the editor cannot be loaded.
export function startEditor () {
  editor ??= import('lexxy').then(({ configure }) => {
    configure({ default: { attachments: false, codeBlocks: false, headings: ['h2', 'h3'], inlineCode: false, markdown: false, remoteImages: false } })
    return customElements.whenDefined('lexxy-editor')
  })
  return editor
}

// Loads the editor of long texts, which no other page needs, and gives its tools for tables, which
// are only in English, the words of the workspace.
export default class extends Controller {
  static values = { words: Object }

  #observer

  connect () {
    startEditor()
    this.#observer = new MutationObserver(() => this.#translate())
    this.#observer.observe(this.element, { childList: true, subtree: true })
  }

  disconnect () {
    this.#observer.disconnect()
  }

  // A button that makes a heading or a quote of a line leaves the whole line selected, and the next key
  // would delete it.
  keepCaret () {
    if (!getSelection().isCollapsed) return

    requestAnimationFrame(() => {
      const selection = getSelection()
      if (!selection.isCollapsed && this.element.contains(selection.focusNode)) selection.collapseToEnd()
    })
  }

  #translate () {
    for (const tools of this.element.getElementsByTagName('lexxy-table-tools')) {
      for (const button of tools.getElementsByTagName('button')) this.#translateButton(button)
    }
  }

  // Only when it changes, because this also is a change that the observer sees.
  #translateButton (button) {
    const { action, childType, direction } = button.dataset
    if (action) {
      const words = this.wordsValue[[action, childType, direction].filter(word => word && word !== 'undefined').join('_')]
      const label = button.lastElementChild
      if (label.textContent !== words) label.textContent = words
      button.setAttribute('aria-label', words)
    } else {
      const [, count, unit] = button.textContent.match(/^(\d+) (row|column)s?$/) ?? []
      if (count) button.textContent = `${count} ${this.wordsValue[count === '1' ? unit : `${unit}s`]}`
    }
  }
}
