import "@hotwired/turbo-rails"
import "controllers"

// With the frame after a stream, Turbo gives the focus back to the field that had it when the stream came,
// also when the person has gone to another one meanwhile. What they type next would go to the wrong field.
addEventListener('turbo:before-stream-render', () => {
  const before = document.activeElement
  requestAnimationFrame(() => {
    const now = document.activeElement
    // After Turbo, which acts in this same frame.
    if (now !== before && now !== document.body) setTimeout(() => now.focus())
  })
})
