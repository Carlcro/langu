const AudioPlayer = {
  mounted() {
    this.audio = this.el.querySelector("audio")
    this.tickInterval = null
    this.timestamps = [] // [[start, end], ...]
    this.lastActiveIdx = null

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

    // Remove previous highlight
    const prev = document.querySelector("[data-active='true']")
    if (prev) {
      prev.setAttribute("data-active", "false")
      prev.classList.remove("bg-primary", "text-primary-content")
    }

    // Add new highlight
    if (activeIdx !== null) {
      const el = document.querySelector(`[data-seg-idx='${activeIdx}']`)
      if (el) {
        el.setAttribute("data-active", "true")
        el.classList.add("bg-primary", "text-primary-content")
        el.scrollIntoView({ behavior: "smooth", block: "center" })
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
  },
}

export default AudioPlayer
