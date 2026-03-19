# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Langu is a Phoenix 1.8 web application for language learning through immersion content. Users watch YouTube videos, listen to podcasts, or generate AI content — all with real-time karaoke word highlighting, click-to-translate, vocabulary saving, and spaced repetition practice.

Built with Elixir ~> 1.15, PostgreSQL (via postgrex + ecto_sql), LiveView 1.1, Tailwind CSS v4 with daisyUI, and Bandit HTTP server.

**Deployed at:** https://langu.fly.dev (Fly.io, Frankfurt region)

## Common Commands

```bash
mix setup              # Full project setup (deps, DB create/migrate/seed, assets)
mix phx.server         # Start dev server (localhost:4000)
mix test               # Run all tests
mix test test/path_test.exs           # Run a single test file
mix test test/path_test.exs:42        # Run test at specific line
mix test --failed                     # Re-run previously failed tests
mix format             # Format all Elixir files
mix precommit          # Run before committing: compile (warnings as errors) + format + test
```

### Deployment

```bash
fly deploy             # Deploy to Fly.io (builds Docker image remotely)
fly logs --app langu   # View production logs
fly secrets set KEY=val --app langu   # Set environment variables
```

## Architecture

- **`lib/langu/`** — Domain/business logic layer (OTP app, Repo, Mailer)
- **`lib/langu_web/`** — Web layer (endpoint, router, controllers, components, LiveViews)
- **`lib/langu_web.ex`** — Macro module defining `use LanguWeb, :controller/:live_view/:html` etc. Add app-wide imports to `html_helpers/0` here
- **`lib/langu_web/components/core_components.ex`** — Reusable UI components (`<.input>`, `<.button>`, `<.flash>`, `<.icon>`, `<.header>`)
- **`lib/langu_web/components/layouts.ex`** — Layout components including `<Layouts.app>`, `<Layouts.flash_group>`, `<Layouts.theme_toggle>`
- **`config/`** — Environment configs; production uses `runtime.exs` with env vars (`DATABASE_URL`, `SECRET_KEY_BASE`, `PHX_HOST`)
- **`assets/css/app.css`** — Tailwind v4 config (no tailwind.config.js), daisyUI plugin, custom themes
- **`assets/js/app.js`** — LiveView JS setup, hooks (Player, AudioPlayer, WordSelect), topbar; all JS must go through this bundle
- **`assets/js/hooks/`** — LiveView Hook modules (`player.js` for YouTube, `audio_player.js` for podcasts/AI, `word_select.js` for click/drag translation)
- **`test/support/conn_case.ex`** — HTTP test helper; **`data_case.ex`** — DB test helper with sandbox

### Contexts

- **`Langu.Accounts`** — User auth (passwordless magic link via `phx.gen.auth`, pbkdf2, token-based sessions). Auto-confirms on registration (no mailer needed in prod).
- **`Langu.Content`** — Sources (YouTube/podcast/AI), Transcripts (status-tracked), Segments (word-level timestamps)
- **`Langu.Content.YouTube`** — Fetches captions from YouTube page HTML, downloads audio via yt-dlp (Python), transcribes with Whisper
- **`Langu.Content.Podcast`** — Downloads podcast audio from direct URLs, transcribes with Whisper. Supports RSS feed parsing to browse episodes.
- **`Langu.Content.Whisper`** — OpenAI Whisper API for word-level transcription (~50ms accuracy). Auto-chunks files >25MB via AudioChunker.
- **`Langu.Content.AudioChunker`** — Splits large audio with ffmpeg, transcribes each chunk, merges timestamps with correct offsets.
- **`Langu.Content.AIGenerator`** — Generates content using GPT-4o-mini (script) + OpenAI TTS (audio) + Whisper (alignment). Supports 6 content types: Dialogue, Interview, Debate (two voices), Story, News, Monologue (one voice). Per-line Whisper alignment for accurate karaoke sync.
- **`Langu.Content.LevelDetector`** — Auto-detects CEFR level (A1-C2) from transcript text using GPT-4o-mini.
- **`Langu.Content.RSS`** — Parses podcast RSS feeds to extract episode list with titles, audio URLs, duration.
- **`Langu.Vocabulary`** — Translations (global DB cache, unique per word+language pair via GPT-4o-mini), SavedWords (per-user deck with SM-2 spaced repetition)
- **`Langu.Vocabulary.Translator`** — GPT-4o-mini translation with pronunciation and grammar notes. Results cached in translations table.
- **`Langu.Vocabulary.AnkiExport`** — Exports saved vocabulary as Anki-compatible TSV files.

### External Dependencies

- **yt-dlp** (Python, `pip install yt-dlp`) — YouTube audio/metadata extraction. Use `python3` on Linux, `python` on Windows.
- **OpenAI API** — Whisper (transcription), GPT-4o-mini (translation, script generation, level detection), TTS (text-to-speech); key in `.env` as `OPENAI_API_KEY`
- **ffmpeg** — Audio chunking (>25MB files), silence generation, audio stitching for AI dialogue, audio clip extraction

### Key Routes

- `/` — Landing page (redirects logged-in users to `/library`)
- `/library` — Shared content library with CEFR level and type filters. All users see all content.
- `/player/:id` — Karaoke player with transcript sync, click/drag word translation, vocabulary saving
- `/create` — AI content generator (topic, level, content type, voice selection)
- `/practice` — SM-2 spaced repetition flashcards for saved vocabulary
- `/vocabulary/export` — Download saved words as Anki-compatible TSV
- `/users/register`, `/users/log-in`, `/users/settings` — Auth pages

### Key Features

- **Karaoke highlighting** — Client-side JS binary search on word timestamps, synced to YouTube iframe or HTML5 audio player
- **Word/phrase translation** — Click a word or drag to select a phrase. GPT-4o-mini translates with pronunciation and grammar notes. Cached in DB.
- **Vocabulary saving** — Save/unsave words from translation tooltip. Saved words underlined in transcript.
- **AI content generation** — 6 content types, two-voice dialogue with parallel TTS + per-line Whisper alignment, ffmpeg audio stitching with silence gaps
- **Large file support** — Audio files >25MB auto-chunked with ffmpeg for Whisper transcription (up to 200MB)
- **Anki export** — Download saved vocabulary as TSV with HTML-formatted back cards

## Key Conventions

### Elixir & Phoenix
- Use `Req` (`:req`) for HTTP requests — never HTTPoison, Tesla, or :httpc
- No index access on lists (`mylist[0]` is invalid) — use `Enum.at/2`
- Variables are immutable; must bind block expression results (`socket = if ... do ... end`)
- Never nest multiple modules in one file
- Never use map access syntax on structs — use dot notation or `Ecto.Changeset.get_field/2`
- Predicate functions: use `?` suffix, no `is_` prefix (reserve `is_` for guards)
- Router `scope` blocks auto-alias — don't add redundant aliases

### LiveView
- Wrap templates with `<Layouts.app flash={@flash}>` (Layouts is already aliased)
- Use streams for collections (`stream/3`, `stream_delete/3`), never `phx-update="append"/"prepend"`
- Streams aren't enumerable — to filter, refetch and `stream(..., reset: true)`
- Use `<.link navigate={}>` / `<.link patch={}>` — never `live_redirect`/`live_patch`
- Forms: always use `to_form/2` in LiveView, `<.form for={@form}>` in template, never pass changeset directly
- Hooks with own DOM management need both `phx-hook` and `phx-update="ignore"`
- No inline `<script>` tags — write JS in `assets/js/` and import in app.js

### HEEx Templates
- Use `{...}` for attribute interpolation, `{@assign}` for body values
- Use `<%= ... %>` only for block constructs (if/case/cond/for) in tag bodies
- Class lists must use `[...]` syntax: `class={["base", @flag && "extra"]}`
- Comments: `<%!-- comment --%>`
- Literal curly braces in code blocks need `phx-no-curly-interpolation` on parent tag
- Never use `<% Enum.each %>` — use `:for` or `<%= for ... do %>`

### CSS & Assets
- Tailwind v4 — configured via `@import` in app.css, no config.js
- Never use `@apply` in raw CSS
- Write custom Tailwind components rather than relying on daisyUI classes
- All vendor deps must be imported through app.js/app.css bundles
- **Theme: Botanical Garden** — The app uses a custom "Botanical Garden" daisyUI theme (light + dark) defined in `app.css`. Colors are fresh greens, warm terracotta, and golden amber. Keep new UI consistent with this palette (use daisyUI semantic classes like `primary`, `secondary`, `accent`, `neutral`).

### Ecto
- Always preload associations needed in templates
- Schema fields use `:string` type even for text columns
- Fields set programmatically (e.g. `user_id`) must not be in `cast` calls
- `validate_number/2` does not support `:allow_nil`

### Testing
- Test against element IDs and selectors, not raw HTML content
- Use `LazyHTML` selectors for debugging: `LazyHTML.filter(document, "selector")`
- Use `Phoenix.LiveViewTest` functions (`render_submit/2`, `render_change/2`, `element/2`, `has_element?/2`)
- Use `Ecto.Adapters.SQL.Sandbox` for async test isolation

## Dev Routes (development only)
- `/dev/dashboard` — Phoenix LiveDashboard
- `/dev/mailbox` — Swoosh email preview
