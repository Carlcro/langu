# Langu

Learn a language by immersing yourself in content you actually want to consume.
Langu turns YouTube videos, podcasts, and generated dialogues in your target
language into interactive lessons: the transcript scrolls along **karaoke-style**,
word by word, in sync with the audio; click any word (or drag to select a
phrase) for an instant translation with pronunciation and grammar notes; save
what you don't know; and drill it later with spaced-repetition flashcards.

## Why it exists

Textbook material is safe but boring, and authentic media is interesting but
hard to learn from — you constantly pause, look up words, and lose the thread.
Langu removes that friction. Transcripts, translations, and word-level timing
are produced automatically, so you can stay inside real content and keep the
flow. It's built for **self-directed learners** who'd rather learn from a
podcast or a YouTube video than a workbook.

A deliberate architectural bet: the content library is **shared and
deduplicated**. Any given video or podcast is transcribed once and then served
to everyone, so cost per user trends toward zero and the growing
transcript/translation database becomes the product's real asset.

## Features

- **Karaoke word highlighting** synced to a YouTube iframe or an HTML5 audio
  player (client-side binary search over word timestamps)
- **Click-to-translate** — click a word or drag to select a phrase for an
  instant translation with IPA pronunciation and grammar notes; results are
  cached in the database per word + language pair
- **Vocabulary saving** — save words straight from the translation tooltip;
  saved words are underlined in the transcript
- **Spaced repetition** — practise saved vocabulary with SM-2 scheduled 3D flip
  cards
- **AI content generation** — generate lessons in six formats (Dialogue,
  Interview, Debate as two voices; Story, News, Monologue as one voice) with
  two-voice text-to-speech, per-line timestamp alignment, and CEFR-appropriate
  speaking speed
- **Content pipeline** — fetch YouTube captions or transcribe podcast/RSS
  episodes, with background processing and live progress notifications
- **Shared library** with CEFR level (A1–C2) and content-type filters, plus
  automatic level detection
- **Anki export** — download your saved vocabulary as a TSV deck
- **Multi-language** — learn French, Spanish, German, or English
- **PWA** — installable, with a floating mobile audio player (play/pause + 5s
  rewind)

## Tech stack

Elixir · Phoenix 1.8 + **LiveView 1.1** · Bandit HTTP server · PostgreSQL
(Ecto) · Tailwind CSS v4 + daisyUI (custom "Botanical Garden" theme) · `Req` for
HTTP. No Node toolchain — assets build through the Elixir `esbuild`/`tailwind`
wrappers.

External services:

- **Anthropic Claude** — word/phrase translation, AI script generation, and CEFR
  level detection
- **ElevenLabs** — Scribe speech-to-text for transcription, and timestamped
  text-to-speech for generated dialogue
- **yt-dlp** (Python) for YouTube audio/metadata and **ffmpeg** for audio
  stitching and clipping

Deployed on **Fly.io** (Frankfurt region) at <https://langu.fly.dev>, with a
persistent volume for generated/downloaded audio.

## Running locally

**Prerequisites:** Elixir & Erlang/OTP, PostgreSQL, and — for the content
pipeline — `ffmpeg`, `python3`, and `yt-dlp` (`pip install yt-dlp`).

```bash
mix setup          # install deps, create + migrate + seed the DB, build assets
mix phx.server     # or: iex -S mix phx.server
```

Then visit <http://localhost:4000>.

Set these API keys in your environment (e.g. a local `.env` / your shell) before
using translation, transcription, or generation:

```bash
CLAUDE_API_KEY=...        # Anthropic — translation, script + level detection
ELEVENLABS_API_KEY=...    # ElevenLabs — transcription + text-to-speech
```

## Common commands

```bash
mix test           # run the test suite
mix format         # format all Elixir files
mix precommit      # compile (warnings as errors) + unlock unused deps + format + test
mix assets.deploy  # minified production asset build
```

## Deployment

Deploys to **Fly.io** via a remote Docker build (the image bundles ffmpeg,
python3, and yt-dlp). Database migrations run automatically on release
(`fly.toml` `release_command`).

```bash
fly deploy
fly logs --app langu
fly secrets set CLAUDE_API_KEY=... ELEVENLABS_API_KEY=... --app langu
```

Production also expects `DATABASE_URL`, `SECRET_KEY_BASE`, and `PHX_HOST` (see
`config/runtime.exs`).

## Project layout

```
lib/langu/            # Domain logic: Accounts, Content (YouTube/Podcast/AI), Vocabulary
lib/langu_web/        # Web layer: router, LiveViews, components, layouts
assets/               # Tailwind v4 CSS + LiveView JS hooks (player, audio, word-select)
config/               # Env configs; runtime.exs drives production
priv/                 # Migrations, seeds, static assets (PWA manifest + service worker)
```

See [`CLAUDE.md`](./CLAUDE.md) for architecture and conventions, and
[`SPEC.md`](./SPEC.md) for the product vision.
