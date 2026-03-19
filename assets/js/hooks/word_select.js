// Inline SVG icons for the tooltip (no server dependency)
const BOOKMARK = `<svg class="size-4" fill="none" viewBox="0 0 24 24" stroke-width="1.5" stroke="currentColor"><path stroke-linecap="round" stroke-linejoin="round" d="M17.593 3.322c1.1.128 1.907 1.077 1.907 2.185V21L12 17.25 4.5 21V5.507c0-1.108.806-2.057 1.907-2.185a48.507 48.507 0 0 1 11.186 0Z"/></svg>`
const BOOKMARK_FILL = `<svg class="size-4 bookmark-saved" fill="currentColor" viewBox="0 0 24 24"><path fill-rule="evenodd" d="M6.32 2.577a49.255 49.255 0 0 1 11.36 0c1.497.174 2.57 1.46 2.57 2.93V21a.75.75 0 0 1-1.085.67L12 18.089l-7.165 3.583A.75.75 0 0 1 3.75 21V5.507c0-1.47 1.073-2.756 2.57-2.93Z" clip-rule="evenodd"/></svg>`
const X_SVG = `<svg class="size-3.5" fill="none" viewBox="0 0 24 24" stroke-width="1.5" stroke="currentColor"><path stroke-linecap="round" stroke-linejoin="round" d="M6 18 18 6M6 6l12 12"/></svg>`
const BULB = `<svg class="size-3 shrink-0" fill="currentColor" viewBox="0 0 20 20"><path d="M10 1a6 6 0 0 0-3.815 10.631C7.237 12.5 8 13.443 8 14.456v.644a.75.75 0 0 0 .75.75h2.5a.75.75 0 0 0 .75-.75v-.644c0-1.013.762-1.957 1.815-2.825A6 6 0 0 0 10 1ZM8.863 17.414a.75.75 0 0 0-.726.57 2.003 2.003 0 0 0 3.726 0 .75.75 0 0 0-.726-.57H8.863Z"/></svg>`

const WordSelect = {
  mounted() {
    this.selecting = false
    this.startIndex = null
    this.currentIndex = null
    this.saved = false
    this.anchor = null
    this.open = false

    this.createTooltip()
    this.bindDrag()
    this.bindServer()
  },

  /* ── Tooltip DOM ─────────────────────────────────────── */

  createTooltip() {
    let t = document.getElementById("translation-tooltip")
    if (t) { this.tip = t; this.wireButtons(); return }

    t = document.createElement("div")
    t.id = "translation-tooltip"
    t.className = "translation-tooltip w-80 max-w-[calc(100vw-1.5rem)]"
    t.innerHTML = `
      <div class="tooltip-arrow bg-base-100 border border-base-300"></div>
      <div class="relative rounded-xl bg-base-100 shadow-2xl border border-base-300 overflow-hidden">
        <div class="tooltip-accent h-1 bg-primary/40 origin-left"></div>
        <div class="tooltip-body p-4 space-y-3">
          <div class="flex items-start justify-between gap-2">
            <div class="min-w-0">
              <h3 data-tt-word class="font-display text-lg font-bold leading-tight"></h3>
              <p data-tt-pron class="text-xs text-base-content/35 mt-0.5 font-medium hidden"></p>
            </div>
            <button data-tt-close class="btn btn-ghost btn-xs btn-circle text-base-content/25 hover:text-base-content/50 shrink-0 -mt-0.5 -mr-1">${X_SVG}</button>
          </div>
          <div data-tt-loading class="py-3">
            <div class="tt-breathe"></div>
          </div>
          <div data-tt-result class="hidden">
            <div class="border-t border-base-300/40 pt-3 animate-fade-up">
              <p data-tt-trans class="text-lg font-semibold"></p>
              <p data-tt-gram class="text-xs text-base-content/35 mt-1.5 leading-relaxed hidden"></p>
            </div>
          </div>
          <div data-tt-save-wrap class="hidden pt-2">
            <button data-tt-save class="w-full flex items-center justify-center gap-2 rounded-lg py-2 text-sm font-medium cursor-pointer transition-colors duration-150 border border-primary/30 text-primary hover:bg-primary hover:text-primary-content">
              ${BOOKMARK}<span data-tt-save-label>Save to deck</span>
            </button>
          </div>
        </div>
      </div>`
    document.body.appendChild(t)
    this.tip = t
    this.wireButtons()
  },

  wireButtons() {
    this.tip.querySelector("[data-tt-close]").addEventListener("click", () => {
      this.close()
    })
    this.tip.querySelector("[data-tt-save]").addEventListener("click", () => {
      const wasSaved = this.saved
      // Optimistic — flip UI instantly
      this.setSaved(!wasSaved)
      this.pushEvent(wasSaved ? "unsave_word" : "save_word", {})
    })
  },

  /* ── Drag-to-select ──────────────────────────────────── */

  bindDrag() {
    this.el.addEventListener("mousedown", (e) => {
      const w = e.target.closest("[data-word-index]")
      if (!w) return
      this.selecting = true
      this.startIndex = parseInt(w.dataset.wordIndex)
      this.currentIndex = this.startIndex
      this.highlightRange(this.startIndex, this.startIndex)
      e.preventDefault()
    })

    this.el.addEventListener("mousemove", (e) => {
      if (!this.selecting) return
      const w = e.target.closest("[data-word-index]")
      if (!w) return
      const idx = parseInt(w.dataset.wordIndex)
      if (idx !== this.currentIndex) {
        this.currentIndex = idx
        this.highlightRange(
          Math.min(this.startIndex, this.currentIndex),
          Math.max(this.startIndex, this.currentIndex)
        )
      }
    })

    document.addEventListener("mouseup", () => {
      if (!this.selecting) return
      this.selecting = false

      const from = Math.min(this.startIndex, this.currentIndex)
      const to = Math.max(this.startIndex, this.currentIndex)

      // Gather word text from DOM — zero latency
      const words = []
      for (let i = from; i <= to; i++) {
        const el = document.querySelector(`[data-seg-idx='${i}']`)
        if (el) words.push(el.textContent.trim())
      }

      const anchorEl = document.querySelector(`[data-seg-idx='${from}']`)
      if (anchorEl && words.length) {
        // Show tooltip INSTANTLY — no server round-trip
        this.show(anchorEl, words.join(" "))
      }

      // Ask server for translation (async)
      this.pushEvent("select_words", { from, to })
    })

    // Click outside → dismiss
    document.addEventListener("mousedown", (e) => {
      if (!this.open) return
      if (this.tip.contains(e.target)) return
      if (e.target.closest("[data-word-index]")) return
      this.close()
    })
  },

  /* ── Server push events ──────────────────────────────── */

  bindServer() {
    this.handleEvent("translation_result", (d) => {
      const tip = this.tip

      // Hide loading, show result
      tip.querySelector("[data-tt-loading]").classList.add("hidden")
      tip.querySelector("[data-tt-result]").classList.remove("hidden")
      tip.querySelector("[data-tt-trans]").textContent = d.translation

      const pron = tip.querySelector("[data-tt-pron]")
      if (d.pronunciation) { pron.textContent = d.pronunciation; pron.classList.remove("hidden") }

      const gram = tip.querySelector("[data-tt-gram]")
      if (d.grammar_notes) { gram.textContent = d.grammar_notes; gram.classList.remove("hidden") }
      else { gram.classList.add("hidden") }

      // Save button
      tip.querySelector("[data-tt-save-wrap]").classList.remove("hidden")
      this.setSaved(d.saved)

      // Reposition — content is taller now
      this.reposition()
    })

    this.handleEvent("translation_error", () => {
      const ld = this.tip.querySelector("[data-tt-loading]")
      ld.innerHTML = '<p class="text-xs text-error/60">Translation failed</p>'
    })

    this.handleEvent("save_state", ({ saved }) => {
      // Only update if server disagrees with optimistic state (error correction)
      if (saved !== this.saved) this.setSaved(saved)
    })
  },

  /* ── Show / position / hide ──────────────────────────── */

  show(anchorEl, wordText) {
    this.anchor = anchorEl
    this.open = true
    const tip = this.tip

    // Reset content
    tip.querySelector("[data-tt-word]").textContent = wordText
    tip.querySelector("[data-tt-pron]").classList.add("hidden")
    tip.querySelector("[data-tt-loading]").classList.remove("hidden")
    tip.querySelector("[data-tt-result]").classList.add("hidden")
    tip.querySelector("[data-tt-gram]").classList.add("hidden")
    tip.querySelector("[data-tt-save-wrap]").classList.add("hidden")
    this.saved = false

    // Step 1: Make visible but transparent for measurement (NO transition yet)
    tip.style.transition = "none"
    tip.style.position = "fixed"
    tip.style.zIndex = "60"
    tip.style.display = "block"
    tip.style.opacity = "0"
    tip.style.transform = "scale(0.92)"
    tip.style.pointerEvents = "none"

    // Step 2: Force synchronous layout — this is what makes it instant
    const w = tip.offsetWidth
    const h = tip.offsetHeight

    // Step 3: Position
    this.positionAt(anchorEl, w, h)

    // Step 4: Animate in — enable transition THEN change values
    // The void read forces the browser to flush the "before" state
    void tip.offsetWidth
    tip.style.transition = "opacity 0.18s ease-out, transform 0.22s cubic-bezier(0.34, 1.4, 0.64, 1)"
    tip.style.opacity = "1"
    tip.style.transform = "scale(1)"
    tip.style.pointerEvents = "auto"
  },

  reposition() {
    if (!this.anchor || !this.open) return
    const tip = this.tip
    tip.style.transition = "top 0.15s ease-out, left 0.15s ease-out"
    this.positionAt(this.anchor, tip.offsetWidth, tip.offsetHeight)
  },

  positionAt(el, tw, th) {
    const r = el.getBoundingClientRect()
    const M = 12, G = 10
    let top = r.top - th - G, placement = "above"
    if (top < M) { top = r.bottom + G; placement = "below" }
    if (top + th > innerHeight - M) { top = Math.max(M, (innerHeight - th) / 2); placement = "center" }
    let left = r.left + r.width / 2 - tw / 2
    left = Math.max(M, Math.min(left, innerWidth - tw - M))

    const tip = this.tip
    tip.style.top = `${top}px`
    tip.style.left = `${left}px`
    tip.dataset.placement = placement

    // Arrow
    const arrowX = Math.max(16, Math.min(r.left + r.width / 2 - left, tw - 16))
    const arrow = tip.querySelector(".tooltip-arrow")
    if (arrow) {
      arrow.style.left = `${arrowX}px`
      if (placement === "below") {
        arrow.style.top = "-6px"
        arrow.style.bottom = ""
      } else {
        arrow.style.bottom = "-6px"
        arrow.style.top = ""
      }
    }
  },

  close() {
    const tip = this.tip
    tip.style.transition = "opacity 0.12s ease-in, transform 0.12s ease-in"
    tip.style.opacity = "0"
    tip.style.transform = "scale(0.95)"
    tip.style.pointerEvents = "none"
    this.open = false
    this.clearHighlight()
    this.pushEvent("close_tooltip", {})
  },

  setSaved(saved) {
    this.saved = saved
    const btn = this.tip.querySelector("[data-tt-save]")
    const label = btn.querySelector("[data-tt-save-label]")
    if (saved) {
      btn.querySelector("svg").outerHTML = BOOKMARK_FILL
      label.textContent = "In your deck"
      btn.className = "w-full flex items-center justify-center gap-2 rounded-lg py-2 text-sm font-medium cursor-pointer transition-colors duration-150 bg-primary/10 border border-primary/20 text-primary hover:bg-primary/5 hover:border-primary/10"
    } else {
      btn.querySelector("svg").outerHTML = BOOKMARK
      label.textContent = "Save to deck"
      btn.className = "w-full flex items-center justify-center gap-2 rounded-lg py-2 text-sm font-medium cursor-pointer transition-colors duration-150 border border-primary/30 text-primary hover:bg-primary hover:text-primary-content"
    }
  },

  /* ── Highlight helpers ───────────────────────────────── */

  highlightRange(from, to) {
    this.clearHighlight()
    for (let i = from; i <= to; i++) {
      const el = this.el.querySelector(`[data-word-index="${i}"]`)
      if (el) el.classList.add("bg-secondary/30")
    }
  },

  clearHighlight() {
    this.el.querySelectorAll("[data-word-index]").forEach(el =>
      el.classList.remove("bg-secondary/30")
    )
  },

  destroyed() {
    const t = document.getElementById("translation-tooltip")
    if (t) t.remove()
  },
}

export default WordSelect
