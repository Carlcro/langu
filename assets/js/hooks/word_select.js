const WordSelect = {
  mounted() {
    this.selecting = false
    this.startIndex = null
    this.currentIndex = null

    this.el.addEventListener("mousedown", (e) => {
      const word = e.target.closest("[data-word-index]")
      if (!word) return

      this.selecting = true
      this.startIndex = parseInt(word.dataset.wordIndex)
      this.currentIndex = this.startIndex
      this.highlightRange(this.startIndex, this.startIndex)

      e.preventDefault() // prevent text selection
    })

    this.el.addEventListener("mousemove", (e) => {
      if (!this.selecting) return

      const word = e.target.closest("[data-word-index]")
      if (!word) return

      const idx = parseInt(word.dataset.wordIndex)
      if (idx !== this.currentIndex) {
        this.currentIndex = idx
        this.highlightRange(
          Math.min(this.startIndex, this.currentIndex),
          Math.max(this.startIndex, this.currentIndex)
        )
      }
    })

    document.addEventListener("mouseup", (e) => {
      if (!this.selecting) return
      this.selecting = false

      const from = Math.min(this.startIndex, this.currentIndex)
      const to = Math.max(this.startIndex, this.currentIndex)

      this.clearHighlight()
      this.pushEvent("select_words", { from: from, to: to })
    })
  },

  highlightRange(from, to) {
    // Clear previous selection highlights
    this.el.querySelectorAll("[data-word-index]").forEach((el) => {
      el.classList.remove("bg-secondary/30")
    })

    // Highlight the range
    for (let i = from; i <= to; i++) {
      const el = this.el.querySelector(`[data-word-index="${i}"]`)
      if (el) {
        el.classList.add("bg-secondary/30")
      }
    }
  },

  clearHighlight() {
    this.el.querySelectorAll("[data-word-index]").forEach((el) => {
      el.classList.remove("bg-secondary/30")
    })
  },
}

export default WordSelect
