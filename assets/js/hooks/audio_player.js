const AudioPlayer = {
  mounted() {
    this.audio = this.el.querySelector("audio")
    this.animFrame = null
    this.timestamps = []       // [[start, end], ...]
    this.effectiveEnd = []     // Extended end times for gapless highlighting
    this.segElements = []      // Cached DOM elements for O(1) lookup
    this.lastActiveIdx = null
    this._activeEl = null
    this.lastLineIdx = null

    // Receive segment timestamps from server
    this.handleEvent("segment_timestamps", ({ timestamps }) => {
      this.timestamps = timestamps
      // Pre-compute gapless end times: if the gap to the next word is < 300ms,
      // extend this word's highlight to the next word's start time.
      // This eliminates brief un-highlighted flickers between words.
      this.effectiveEnd = timestamps.map((ts, i) => {
        if (i < timestamps.length - 1) {
          const gap = timestamps[i + 1][0] - ts[1]
          return gap < 0.3 ? timestamps[i + 1][0] : ts[1]
        }
        return ts[1]
      })
      // Cache DOM elements after a microtask (elements may not exist yet on first render)
      requestAnimationFrame(() => this.cacheElements())
    })

    this.audio.addEventListener("loadedmetadata", () => {
      this.pushEvent("player_ready", { duration: this.audio.duration })
    })

    this.audio.addEventListener("play", () => {
      this.startTicking()
      this.pushEvent("player_state", { state: "playing" })
    })

    this.audio.addEventListener("pause", () => {
      this.stopTicking()
      this.pushEvent("player_state", { state: "paused" })
    })

    this.audio.addEventListener("ended", () => {
      this.stopTicking()
      this.pushEvent("player_state", { state: "ended" })
    })

    this.handleEvent("seek", ({ time }) => {
      this.audio.currentTime = time
    })

    this.handleEvent("set_speed", ({ speed }) => {
      this.audio.playbackRate = speed
    })

    // Mobile controls: toggle playback
    this.handleEvent("toggle_playback", () => {
      if (this.audio.paused) this.audio.play()
      else this.audio.pause()
    })

    // Mobile controls: rewind N seconds
    this.handleEvent("rewind", ({ seconds }) => {
      this.audio.currentTime = Math.max(0, this.audio.currentTime - seconds)
    })

    // Spacebar toggle in focus mode
    this._onKeydown = (e) => {
      if (e.code !== "Space") return
      const page = document.getElementById("player-page")
      if (!page) return
      e.preventDefault()
      if (this.audio.paused) this.audio.play()
      else this.audio.pause()
    }
    document.addEventListener("keydown", this._onKeydown)
  },

  cacheElements() {
    this.segElements = []
    for (let i = 0; i < this.timestamps.length; i++) {
      this.segElements[i] = document.querySelector(`[data-seg-idx='${i}']`)
    }
  },

  highlightWord(time) {
    // Binary search using gapless effective end times
    let activeIdx = null
    const ts = this.timestamps
    const ee = this.effectiveEnd
    let lo = 0, hi = ts.length - 1

    while (lo <= hi) {
      const mid = (lo + hi) >> 1
      if (time >= ts[mid][0] && time < ee[mid]) {
        activeIdx = mid
        break
      } else if (time < ts[mid][0]) {
        hi = mid - 1
      } else {
        lo = mid + 1
      }
    }

    if (activeIdx === this.lastActiveIdx) return
    this.lastActiveIdx = activeIdx

    // Remove previous highlight using cached reference (no DOM query)
    const prev = this._activeEl
    if (prev) {
      prev.setAttribute("data-active", "false")
      prev.classList.remove("bg-primary", "text-primary-content")
    }

    if (activeIdx !== null) {
      const el = this.segElements[activeIdx]
      if (!el) return

      this._activeEl = el
      el.setAttribute("data-active", "true")
      el.classList.add("bg-primary", "text-primary-content")

      // Line-level dimming in focus mode
      const page = document.getElementById("player-page")
      const isFocus = page && page.dataset.viewMode === "focus"
      const newLine = el.closest("[data-line-idx]")

      if (isFocus && newLine) {
        const lineIdx = newLine.dataset.lineIdx
        if (lineIdx !== this.lastLineIdx) {
          this.lastLineIdx = lineIdx
          document.querySelectorAll(".transcript-line").forEach(l => {
            l.style.opacity = l.dataset.lineIdx === lineIdx ? "1" : "0.1"
          })
          // Scroll only on line change in focus mode
          newLine.scrollIntoView({ behavior: "smooth", block: "center" })
        }
      } else if (!isFocus) {
        // Split mode: only scroll if the word is outside the visible area
        const container = el.closest("#transcript")
        if (container) {
          const rect = el.getBoundingClientRect()
          const cRect = container.getBoundingClientRect()
          if (rect.bottom > cRect.bottom - 16 || rect.top < cRect.top + 16) {
            el.scrollIntoView({ behavior: "smooth", block: "nearest" })
          }
        }
      }
    } else {
      this._activeEl = null
    }
  },

  startTicking() {
    this.stopTicking()
    // Re-cache elements in case DOM was updated
    if (this.segElements.length === 0) this.cacheElements()

    const tick = () => {
      if (this.audio && !this.audio.paused) {
        this.highlightWord(this.audio.currentTime)
      }
      this.animFrame = requestAnimationFrame(tick)
    }
    this.animFrame = requestAnimationFrame(tick)
  },

  stopTicking() {
    if (this.animFrame) {
      cancelAnimationFrame(this.animFrame)
      this.animFrame = null
    }
  },

  destroyed() {
    this.stopTicking()
    if (this._onKeydown) document.removeEventListener("keydown", this._onKeydown)
  },
}

export default AudioPlayer
