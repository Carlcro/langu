# Langu — App Specification

> Language learning through real content. Follow along with YouTube videos and podcasts in your target language with karaoke-style word highlighting, instant word translation, and spaced repetition vocabulary practice.

---

## Overview

Langu lets users learn languages by watching YouTube videos or listening to podcasts in their target language. The transcript syncs with playback in real time (karaoke style), users can click any word for an instant translation, save words to a personal vocabulary deck, and practice with spaced repetition flashcards.

Everything is automatic — no manual transcript editing, no manual translations. YouTube captions are fetched instantly for free. Podcasts are transcribed via OpenAI Whisper. Translations are handled by DeepL or Claude API.

---

## Tech Stack

### Single-project architecture — no separate frontend

| Layer | Technology |
|---|---|
| Framework | Elixir + Phoenix |
| UI | Phoenix LiveView (no separate frontend framework) |
| Real-time | Phoenix Channels (WebSockets, built into Phoenix) |
| Database | PostgreSQL via Ecto |
| Background jobs | Oban (built on PostgreSQL, no Redis needed) |
| Transcription | OpenAI Whisper API → migrate to self-hosted faster-whisper at scale |
| Translation | DeepL API or Claude API |
| YouTube captions | YouTube Transcript API (free, instant, word-level timestamps) |
| Audio processing | ffmpeg (chunking audio > 25MB before Whisper) |
| Deployment (early) | Railway or Render |
| Deployment (scale) | Fly.io |
| Mobile (future) | Phoenix LiveView Native (iOS + Android, native components) |

### Why this stack
- Elixir handles high concurrency naturally — many simultaneous transcription jobs and WebSocket connections without tuning
- Oban eliminates Redis as a dependency — job queue runs on PostgreSQL
- Phoenix Channels make real-time karaoke sync a built-in primitive, not a third-party add-on
- LiveView means one codebase for the entire app — no API layer, no CORS, no separate frontend build pipeline
- LiveView Native provides a credible mobile path later without a separate codebase
- Ideal for a solo developer: fewer moving parts, simpler deployment, faster iteration

---

## Core Features

### 1. Content Sources

**YouTube videos**
- User pastes a YouTube URL
- Transcript fetched automatically via YouTube caption API
- Word-level timestamps included — no transcription cost
- Instant, free

**Podcasts**
- User pastes a podcast/MP3 URL or uploads an audio file
- Audio transcribed automatically via OpenAI Whisper
- Word-level timestamps returned
- Long episodes split into chunks via ffmpeg (Whisper API limit: 25MB)

Both sources produce the same internal transcript format. The rest of the app is identical for both.

---

### 2. Karaoke Mode

The core learning experience. Transcript syncs with playback in real time.

- **Word mode** — each word highlights as it is spoken, past words dim
- **Line mode** — entire current sentence highlights at once
- **Off mode** — plain transcript, no highlighting
- Auto-scroll keeps the active line centered on screen
- Playback speed: 0.5×, 0.75×, 1×, 1.25×, 1.5×
- Click any timestamp to jump to that position

**How it works technically:**
The HTML5 audio/video player is controlled via a LiveView Hook (client-side JS). The browser reports `currentTime` to the LiveView server on each tick. The server calculates which word/segment is active and pushes a diff back to the browser. The browser just renders what the server tells it — no client-side state management needed.

```elixir
def handle_event("time_update", %{"time" => current_time}, socket) do
  active_word = find_active_word(socket.assigns.transcript, current_time)
  {:noreply, assign(socket, active_word: active_word)}
end
```

---

### 3. Word Translation

- User clicks any word in the transcript
- Tooltip appears with: word, phonetic pronunciation, translation, grammar notes
- Powered by DeepL or Claude API
- Translations cached in DB — same word in same language never translated twice

---

### 4. Vocabulary Saving

- User clicks **Save** in the translation tooltip
- Word added to personal vocabulary deck
- Saved words visually marked in transcript (underlined) so users see what they already know
- Vocabulary sidebar visible while watching/listening

---

### 5. Spaced Repetition Practice

- Saved words enter a flashcard practice system
- SM-2 algorithm (same as Anki) schedules review timing per word
- Strength indicator (1–5) shown per word in vocab sidebar
- Practice session shows only due words

---

## Smart Caching & Cost Optimization

This is a core architectural decision — the app gets cheaper per user as it scales.

- Transcripts stored in DB keyed by URL
- Same podcast/video requested by multiple users = Whisper called **once**, everyone else loads from DB instantly at $0
- Oban job deduplication: if two users request the same podcast simultaneously, only one transcription job runs (deduplicated by URL as job ID)
- Translations cached: same word in same language never translated twice
- Over time the transcript and translation DBs become assets that drive marginal cost toward zero

---

## Podcast Transcription Pipeline

```
User pastes podcast URL
  → Check DB — transcript exists? Return instantly ($0 cost)
  → Not found → Oban job created (deduplicated by URL)
  → Download audio
  → Split into chunks if > 25MB via ffmpeg
  → Send chunks to Whisper → word-level transcript returned
  → Stitch chunks together
  → Store in PostgreSQL
  → Push completion to user's browser via Phoenix Channel
  → Frontend renders transcript — identical experience to YouTube
```

YouTube videos skip this entire pipeline. Caption fetch is instant and free.

---

## Cost Estimates — Whisper Transcription

**OpenAI Whisper API:** $0.006/min = ~$0.36 per hour of audio

| Monthly podcast hours | OpenAI API | Self-hosted GPU (faster-whisper) |
|---|---|---|
| 100 hrs | ~$36 | ~$5 |
| 1,000 hrs | ~$360 | ~$30 |
| 10,000 hrs | ~$3,600 | ~$150 |

**Strategy:** Start with OpenAI API (single HTTP call, zero infrastructure). Migrate to self-hosted `faster-whisper` Python sidecar when consistently transcribing hundreds of hours/month. Only the Oban worker changes — nothing else in the app is affected.

---

## Mobile — Future Path

**Phoenix LiveView Native**
- Write UI logic once in Elixir, renders natively on iOS (SwiftUI) and Android (Jetpack Compose)
- Not a WebView wrapper — actual native UI components
- All business logic (transcript sync, karaoke timing, vocab state, spaced repetition) is shared automatically — it lives on the server
- Only platform-specific UI templates need to be written per platform

The karaoke sync is a particularly good fit: the server already owns playback state, so pushing word highlights to a native app is architecturally identical to pushing them to a browser.

Target: implement after web app is stable and LiveView Native ecosystem matures further.

---

## Content Strategy — Future

- Community-curated library of learning content per language and level
- Users submit YouTube videos and podcasts
- Content transcribed once, available to all users for free forever
- Builds a crowdsourced transcript database that improves with every new user
- Pre-transcribe popular content (language learning channels, slow-news podcasts) proactively

This turns the deduplication architecture from a cost optimization into a product moat: more users = larger free library = better experience for everyone.

---

## Project Structure (Phoenix conventions)

```
langu/
  lib/
    langu/                  # Business logic (contexts)
      accounts/                  # User auth
      content/                   # Videos, podcasts, transcripts
      vocabulary/                # Saved words, decks
      practice/                  # Spaced repetition, SM-2
      workers/                   # Oban jobs (transcription etc.)
    linguaflow_web/              # Web layer
      live/                      # LiveView modules (main UI)
        player_live.ex           # Main karaoke player
        practice_live.ex         # Flashcard practice
        library_live.ex          # Content library
      channels/                  # Phoenix Channels
      components/                # Reusable LiveView components
  assets/
    js/
      hooks/
        player.js                # LiveView Hook for audio/video control
  priv/
    repo/migrations/             # Ecto migrations
  config/
    config.exs
    dev.exs
    prod.exs
```

---

## Key External APIs

| Service | Purpose | Cost |
|---|---|---|
| YouTube Transcript API | Fetch captions with word timestamps | Free |
| OpenAI Whisper API | Podcast transcription | $0.006/min |
| DeepL API | Word translation | ~$25/1M chars |
| Claude API | Translation + grammar notes alternative | Per token |
| ffmpeg | Audio chunking | Free (self-hosted) |

---

*Last updated: March 2026*