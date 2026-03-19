const Player = {
  mounted() {
    this.player = null
    this.tickInterval = null
    this.timestamps = [] // [[start, end], ...]
    this.lastActiveIdx = null
    this.lastLineIdx = null

    // Receive segment timestamps from server
    this.handleEvent("segment_timestamps", ({ timestamps }) => {
      this.timestamps = timestamps
    })

    // Load YouTube IFrame API
    if (!window.YT) {
      const tag = document.createElement("script")
      tag.src = "https://www.youtube.com/iframe_api"
      document.head.appendChild(tag)
    }

    // Called when the server sends a video ID to load
    this.handleEvent("load_video", ({ video_id }) => {
      this.initPlayer(video_id)
    })

    // Called when user clicks a timestamp to seek
    this.handleEvent("seek", ({ time }) => {
      if (this.player && this.player.seekTo) {
        this.player.seekTo(time, true)
      }
    })

    // Playback speed control from server
    this.handleEvent("set_speed", ({ speed }) => {
      if (this.player && this.player.setPlaybackRate) {
        this.player.setPlaybackRate(speed)
      }
    })

    // Spacebar toggle in focus mode
    this._onKeydown = (e) => {
      if (e.code !== "Space") return
      const page = document.getElementById("player-page")
      if (!page) return
      e.preventDefault()
      if (!this.player || !this.player.getPlayerState) return
      const state = this.player.getPlayerState()
      if (state === 1) this.player.pauseVideo()
      else this.player.playVideo()
    }
    document.addEventListener("keydown", this._onKeydown)
  },

  initPlayer(videoId) {
    const init = () => {
      if (this.player) {
        this.player.destroy()
      }

      this.player = new YT.Player("yt-player", {
        videoId: videoId,
        width: "100%",
        height: "100%",
        playerVars: {
          autoplay: 0,
          modestbranding: 1,
          rel: 0,
          cc_load_policy: 0,
        },
        events: {
          onReady: () => this.onPlayerReady(),
          onStateChange: (e) => this.onStateChange(e),
        },
      })
    }

    if (window.YT && window.YT.Player) {
      init()
    } else {
      window.onYouTubeIframeAPIReady = init
    }
  },

  onPlayerReady() {
    this.pushEvent("player_ready", {
      duration: this.player.getDuration(),
    })
  },

  onStateChange(event) {
    const state = event.data

    if (state === 1) {
      this.startTicking()
      this.pushEvent("player_state", { state: "playing" })
    } else if (state === 2) {
      this.stopTicking()
      this.pushEvent("player_state", { state: "paused" })
    } else if (state === 0) {
      this.stopTicking()
      this.pushEvent("player_state", { state: "ended" })
    }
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
      if (this.player && this.player.getCurrentTime) {
        const time = this.player.getCurrentTime()
        this.highlightWord(time)
      }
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
    if (this.player && this.player.destroy) {
      this.player.destroy()
    }
  },
}

export default Player
