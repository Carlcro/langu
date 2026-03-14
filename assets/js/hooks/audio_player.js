const AudioPlayer = {
  mounted() {
    this.audio = this.el.querySelector("audio")
    this.tickInterval = null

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

  startTicking() {
    this.stopTicking()
    this.tickInterval = setInterval(() => {
      this.pushEvent("time_update", { time: this.audio.currentTime })
      const active = document.querySelector("[data-active='true']")
      if (active) {
        active.scrollIntoView({ behavior: "smooth", block: "center" })
      }
    }, 100)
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
