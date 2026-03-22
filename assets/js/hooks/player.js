const Player = {
  mounted() {
    this.player = null
    this.animFrame = null
    this.timestamps = []
    this.effectiveEnd = []
    this.segElements = []
    this.lastActiveIdx = null
    this._activeEl = null
    this.lastLineIdx = null

    // Receive segment timestamps from server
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

    // Load YouTube IFrame API
    if (!window.YT) {
      const tag = document.createElement("script")
      tag.src = "https://www.youtube.com/iframe_api"
      document.head.appendChild(tag)
    }

    this.handleEvent("load_video", ({ video_id }) => {
      this.initPlayer(video_id)
    })

    this.handleEvent("seek", ({ time }) => {
      if (this.player && this.player.seekTo) {
        this.player.seekTo(time, true)
      }
    })

    this.handleEvent("set_speed", ({ speed }) => {
      if (this.player && this.player.setPlaybackRate) {
        this.player.setPlaybackRate(speed)
      }
    })

    // Sync play/pause icons with YouTube player state
    this.syncIcons = () => {
      const iconPlay = document.getElementById("icon-play")
      const iconPause = document.getElementById("icon-pause")
      if (!iconPlay || !iconPause || !this.player || !this.player.getPlayerState) return
      const playing = this.player.getPlayerState() === 1
      iconPlay.style.display = playing ? "none" : ""
      iconPause.style.display = playing ? "" : "none"
    }

    // Server push events
    this.handleEvent("toggle_playback", () => {
      if (!this.player || !this.player.getPlayerState) return
      const state = this.player.getPlayerState()
      if (state === 1) this.player.pauseVideo()
      else this.player.playVideo()
    })

    this.handleEvent("rewind", ({ seconds }) => {
      if (!this.player || !this.player.getCurrentTime) return
      const t = Math.max(0, this.player.getCurrentTime() - seconds)
      this.player.seekTo(t, true)
    })

    // Spacebar toggle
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

  cacheElements() {
    this.segElements = []
    for (let i = 0; i < this.timestamps.length; i++) {
      this.segElements[i] = document.querySelector(`[data-seg-idx='${i}']`)
    }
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
    this.syncIcons()
  },

  highlightWord(time) {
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
      if (this.player && this.player.getCurrentTime) {
        this.highlightWord(this.player.getCurrentTime())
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
    if (this.player && this.player.destroy) {
      this.player.destroy()
    }
  },
}

export default Player
