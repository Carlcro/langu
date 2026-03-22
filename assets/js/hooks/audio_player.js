const AudioPlayer = {
  mounted() {
    this.audio = this.el.querySelector("audio")
    this.animFrame = null
    this.timestamps = []
    this.effectiveEnd = []
    this.segElements = []
    this.lastActiveIdx = null
    this._activeEl = null
    this.lastLineIdx = null

    this.handleEvent("segment_timestamps", ({ timestamps }) => {
      this.timestamps = timestamps
      this.effectiveEnd = timestamps.map((ts, i) => {
        if (i < timestamps.length - 1) {
          const gap = timestamps[i + 1][0] - ts[1]
          return gap < 0.3 ? timestamps[i + 1][0] : ts[1]
        }
        return ts[1]
      })
      requestAnimationFrame(() => this.cacheElements())
    })

    this.audio.addEventListener("loadedmetadata", () => {
      this.pushEvent("player_ready", { duration: this.audio.duration })
    })
    if (this.audio.readyState >= 1 && this.audio.duration) {
      this.pushEvent("player_ready", { duration: this.audio.duration })
    }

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

    this.handleEvent("seek", ({ time }) => { this.audio.currentTime = time })
    this.handleEvent("set_speed", ({ speed }) => { this.audio.playbackRate = speed })
    this.handleEvent("toggle_playback", () => {
      if (this.audio.paused) this.audio.play(); else this.audio.pause()
    })
    this.handleEvent("rewind", ({ seconds }) => {
      this.audio.currentTime = Math.max(0, this.audio.currentTime - seconds)
    })

    this._onKeydown = (e) => {
      if (e.code !== "Space") return
      if (!document.getElementById("player-page")) return
      e.preventDefault()
      if (this.audio.paused) this.audio.play(); else this.audio.pause()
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
    let activeIdx = null
    const ts = this.timestamps
    const ee = this.effectiveEnd
    let lo = 0, hi = ts.length - 1
    while (lo <= hi) {
      const mid = (lo + hi) >> 1
      if (time >= ts[mid][0] && time < ee[mid]) { activeIdx = mid; break }
      else if (time < ts[mid][0]) hi = mid - 1
      else lo = mid + 1
    }
    if (activeIdx === this.lastActiveIdx) return
    this.lastActiveIdx = activeIdx
    if (this._activeEl) {
      this._activeEl.setAttribute("data-active", "false")
      this._activeEl.classList.remove("bg-primary", "text-primary-content")
    }
    if (activeIdx !== null) {
      const el = this.segElements[activeIdx]
      if (!el) return
      this._activeEl = el
      el.setAttribute("data-active", "true")
      el.classList.add("bg-primary", "text-primary-content")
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
          newLine.scrollIntoView({ behavior: "smooth", block: "center" })
        }
      } else if (!isFocus) {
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
    if (this.animFrame) { cancelAnimationFrame(this.animFrame); this.animFrame = null }
  },

  destroyed() {
    this.stopTicking()
    if (this._onKeydown) document.removeEventListener("keydown", this._onKeydown)
  },
}

export default AudioPlayer
