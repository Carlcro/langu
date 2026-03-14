const Player = {
  mounted() {
    this.player = null
    this.tickInterval = null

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
  },

  initPlayer(videoId) {
    // Wait for YT API to be ready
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
    // YT.PlayerState: PLAYING=1, PAUSED=2, ENDED=0
    const state = event.data

    if (state === 1) {
      // Playing - start sending time updates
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

  scrollToActive() {
    const active = document.querySelector("[data-active='true']")
    if (active) {
      active.scrollIntoView({ behavior: "smooth", block: "center" })
    }
  },

  startTicking() {
    this.stopTicking()
    this.tickInterval = setInterval(() => {
      if (this.player && this.player.getCurrentTime) {
        const time = this.player.getCurrentTime()
        this.pushEvent("time_update", { time: time })
        this.scrollToActive()
      }
    }, 100) // 10 updates per second for smooth karaoke
  },

  stopTicking() {
    if (this.tickInterval) {
      clearInterval(this.tickInterval)
      this.tickInterval = null
    }
  },

  destroyed() {
    this.stopTicking()
    if (this.player && this.player.destroy) {
      this.player.destroy()
    }
  },
}

export default Player
