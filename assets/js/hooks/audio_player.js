const AudioPlayer = {
  mounted() {
    this.audio = this.el.querySelector("audio")
    this.tickInterval = null
    this.timestamps = [] // [[start, end], ...]
    this.lastActiveIdx = null
    this.lastLineIdx = null

    // Receive segment timestamps from server
    this.handleEvent("segment_timestamps", ({ timestamps }) => {
      this.timestamps = timestamps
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

  highlightWord(time) {
    // Binary search for the active segment
    let activeIdx = null
    const ts = this.timestamps
    let lo = 0, hi = ts.length - 1

    while (lo <= hi) {
      const mid = (lo + hi) >> 1
      if (time >= ts[mid][0] && time < ts[mid][1]) {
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

    // Remove previous word highlight
    const prev = document.querySelector("[data-active='true']")
    if (prev) {
      prev.setAttribute("data-active", "false")
      prev.classList.remove("bg-primary", "text-primary-content")
    }

    // Add new word highlight
    if (activeIdx !== null) {
      const el = document.querySelector(`[data-seg-idx='${activeIdx}']`)
      if (el) {
        el.setAttribute("data-active", "true")
        el.classList.add("bg-primary", "text-primary-content")

        // Line-level dimming in focus mode (pure client-side)
        const page = document.getElementById("player-page")
        const isFocus = page && page.dataset.viewMode === "focus"
        const newLine = el.closest("[data-line-idx]")

        if (isFocus && newLine) {
          const lineIdx = newLine.dataset.lineIdx
          if (lineIdx !== this.lastLineIdx) {
            this.lastLineIdx = lineIdx
            const allLines = document.querySelectorAll(".transcript-line")
            allLines.forEach(l => {
              l.style.opacity = l.dataset.lineIdx === lineIdx ? "1" : "0.1"
            })
          }
        }

        // Scroll: in focus mode center the line, in split mode keep word visible
        const target = isFocus ? (newLine || el) : el
        target.scrollIntoView({ behavior: "smooth", block: isFocus ? "center" : "nearest" })
      }
    }
  },

  startTicking() {
    this.stopTicking()
    this.tickInterval = setInterval(() => {
      this.highlightWord(this.audio.currentTime)
    }, 50) // 20fps for smooth highlighting
  },

  stopTicking() {
    if (this.tickInterval) {
      clearInterval(this.tickInterval)
      this.tickInterval = null
    }
  },

  destroyed() {
    this.stopTicking()
    if (this._onKeydown) document.removeEventListener("keydown", this._onKeydown)
  },
}

export default AudioPlayer
