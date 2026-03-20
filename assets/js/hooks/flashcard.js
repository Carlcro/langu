const Flashcard = {
  mounted() {
    this.cards = []
    this.idx = 0
    this.revealed = false
    this.reviewed = 0
    this.total = 0

    this.handleEvent("flashcard_deck", ({ cards, total }) => {
      this.cards = cards
      this.total = total
      this.idx = 0
      this.reviewed = 0
      this.revealed = false
      if (cards.length > 0) this.renderCard()
    })

    // Click to flip
    this.el.querySelector("[data-fc-front]").addEventListener("click", () => {
      if (!this.revealed) this.flip()
    })

    // Rating buttons
    this.el.querySelectorAll("[data-rate]").forEach(btn => {
      btn.addEventListener("click", () => {
        if (!this.revealed) return
        this.rate(parseInt(btn.dataset.rate))
      })
    })

    // Keyboard: space to flip, 1-4 to rate
    this._onKey = (e) => {
      if (e.code === "Space" && !this.revealed) {
        e.preventDefault()
        this.flip()
      } else if (this.revealed && e.key >= "1" && e.key <= "4") {
        e.preventDefault()
        const q = { "1": 1, "2": 3, "3": 4, "4": 5 }[e.key]
        this.rate(q)
      }
    }
    document.addEventListener("keydown", this._onKey)
  },

  flip() {
    this.revealed = true
    const inner = this.el.querySelector("[data-fc-inner]")
    inner.style.transition = "transform 0.55s cubic-bezier(0.16, 1, 0.3, 1)"
    inner.classList.add("flipped")
  },

  rate(quality) {
    const card = this.cards[this.idx]
    if (!card) return

    // Fire-and-forget to server for SM-2
    this.pushEvent("card_rated", { id: card.id, quality })

    this.reviewed++
    this.idx++
    this.revealed = false

    if (this.idx >= this.cards.length) {
      // All done — tell server to show completion view
      this.pushEvent("session_complete", { reviewed: this.reviewed })
      return
    }

    this.transitionToNext()
  },

  transitionToNext() {
    const scene = this.el.querySelector(".flashcard-scene")
    const inner = this.el.querySelector("[data-fc-inner]")

    // Fade out the whole scene
    scene.style.transition = "opacity 0.18s ease-out"
    scene.style.opacity = "0"

    setTimeout(() => {
      // Scene is invisible — reset everything with no transition
      inner.style.cssText = ""
      inner.classList.remove("flipped")
      this.renderCard()

      // Force layout commit while hidden
      void inner.offsetWidth

      // Fade scene back in
      scene.style.transition = "opacity 0.22s ease-out"
      scene.style.opacity = "1"

      // Clean up scene inline styles
      setTimeout(() => { scene.style.cssText = "" }, 240)
    }, 200)
  },

  renderCard() {
    const card = this.cards[this.idx]
    if (!card) return

    const remaining = this.cards.length - this.idx

    // Progress bar
    const bar = this.el.querySelector("[data-fc-progress]")
    if (bar) {
      const pct = this.total > 0 ? Math.round(this.reviewed / this.total * 100) : 0
      bar.style.width = `${pct}%`
    }

    // Remaining count (in the header, outside the hook element)
    const counter = document.querySelector("[data-fc-remaining]")
    if (counter) counter.textContent = `${remaining} card${remaining !== 1 ? "s" : ""} due`

    // Front
    this.el.querySelector("[data-fc-word]").textContent = card.word
    this.el.querySelector("[data-fc-pron]").textContent = card.pronunciation || ""

    // Back
    this.el.querySelector("[data-fc-word-sm]").textContent = card.word
    this.el.querySelector("[data-fc-trans]").textContent = card.translation
    const pronBack = this.el.querySelector("[data-fc-pron-back]")
    pronBack.textContent = card.pronunciation || ""

    const gram = this.el.querySelector("[data-fc-gram]")
    if (card.grammar_notes) {
      gram.textContent = card.grammar_notes
      gram.classList.remove("hidden")
    } else {
      gram.classList.add("hidden")
    }

    // Strength bars
    this.el.querySelectorAll("[data-fc-str]").forEach((dot, i) => {
      dot.className = i < card.strength
        ? "w-1.5 h-3 rounded-sm bg-primary/60"
        : "w-1.5 h-3 rounded-sm bg-base-300"
    })

    // Review count
    const rev = this.el.querySelector("[data-fc-review]")
    if (rev) rev.textContent = `Review #${card.review_count + 1}`
  },

  destroyed() {
    if (this._onKey) document.removeEventListener("keydown", this._onKey)
  },
}

export default Flashcard
