# Reads what the browser really paints: each text that can be seen, and the colour behind it.
module Contrast
  MEASURE = <<~JS
    const canvas = document.createElement('canvas').getContext('2d', { willReadFrequently: true })
    const rgba = colour => {
      canvas.clearRect(0, 0, 1, 1)
      canvas.fillStyle = colour
      canvas.fillRect(0, 0, 1, 1)
      return [...canvas.getImageData(0, 0, 1, 1).data]
    }
    const light = ([r, g, b]) => [r, g, b].map(c => c / 255).map(c => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)
      .reduce((sum, c, i) => sum + c * [0.2126, 0.7152, 0.0722][i], 0)
    const behind = element => {
      for (let e = element; e; e = e.parentElement) {
        const colour = rgba(getComputedStyle(e).backgroundColor)
        if (colour[3] === 255) return colour
        if (colour[3] > 0) throw new Error('A half transparent background cannot be measured')
      }
      return [255, 255, 255, 255]
    }
    const contrast = (colour, element) => {
      const [front, back] = [light(rgba(colour)), light(behind(element))]
      return (Math.max(front, back) + 0.05) / (Math.min(front, back) + 0.05)
    }
  JS

  TEXTS = MEASURE + <<~JS
    const texts = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
    const seen = []
    while (texts.nextNode()) {
      const element = texts.currentNode.parentElement
      if (!texts.currentNode.data.trim() || element.closest('svg, script, style') || !element.checkVisibility()) continue
      seen.push([texts.currentNode.data.trim(), contrast(getComputedStyle(element).color, element)])
    }
    for (const input of document.querySelectorAll('input')) {
      if (input.value && input.checkVisibility()) seen.push([input.value, contrast(getComputedStyle(input).color, input)])
    }
    return seen
  JS

  FRAMES = MEASURE + <<~JS
    return [...document.querySelectorAll('a[href], button, input')].filter(element => element.checkVisibility() && !element.disabled).map(element => {
      element.focus({ focusVisible: true })
      const style = getComputedStyle(element)
      return [element.textContent.trim() || element.value || element.name, style.outlineStyle === 'none' ? 0 : contrast(style.outlineColor, element.parentElement)]
    })
  JS

  private

  def assert_readable
    texts = page.execute_script(TEXTS)
    assert_not_empty texts
    assert_empty texts.select { |_, contrast| contrast < 4.5 }, current_url
    texts.map(&:first)
  end
end
