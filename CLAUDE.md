# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Langu is a Phoenix 1.8 web application using Elixir ~> 1.15, PostgreSQL (via postgrex + ecto_sql), LiveView 1.1, Tailwind CSS v4 with daisyUI, and Bandit HTTP server.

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

## Architecture

- **`lib/langu/`** — Domain/business logic layer (OTP app, Repo, Mailer)
- **`lib/langu_web/`** — Web layer (endpoint, router, controllers, components, LiveViews)
- **`lib/langu_web.ex`** — Macro module defining `use LanguWeb, :controller/:live_view/:html` etc. Add app-wide imports to `html_helpers/0` here
- **`lib/langu_web/components/core_components.ex`** — Reusable UI components (`<.input>`, `<.button>`, `<.flash>`, `<.icon>`, `<.header>`)
- **`lib/langu_web/components/layouts.ex`** — Layout components including `<Layouts.app>`, `<Layouts.flash_group>`, `<Layouts.theme_toggle>`
- **`config/`** — Environment configs; production uses `runtime.exs` with env vars (`DATABASE_URL`, `SECRET_KEY_BASE`, `PHX_HOST`)
- **`assets/css/app.css`** — Tailwind v4 config (no tailwind.config.js), daisyUI plugin, custom themes
- **`assets/js/app.js`** — LiveView JS setup, hooks (Player), topbar; all JS must go through this bundle
- **`assets/js/hooks/`** — LiveView Hook modules (e.g. `player.js` for YouTube iframe control)
- **`test/support/conn_case.ex`** — HTTP test helper; **`data_case.ex`** — DB test helper with sandbox

### Contexts

- **`Langu.Accounts`** — User auth (email/password via `phx.gen.auth`, pbkdf2, token-based sessions)
- **`Langu.Content`** — Sources (YouTube/podcast URLs), Transcripts (status-tracked), Segments (word-level timestamps)
- **`Langu.Content.YouTube`** — Downloads audio via yt-dlp (Python), delegates transcription to Whisper
- **`Langu.Content.Whisper`** — OpenAI Whisper API integration for word-level transcription (~50ms accuracy)
- **`Langu.Vocabulary`** — Translations (global cache, unique per word+language pair), SavedWords (per-user deck with SM-2 spaced repetition)

### External Dependencies

- **yt-dlp** (Python, `pip install yt-dlp`) — YouTube audio/metadata extraction
- **OpenAI Whisper API** — Transcription with word-level timestamps; key in `.env` as `OPENAI_API_KEY`
- **ffmpeg** — Required for audio chunking if files exceed 25MB Whisper limit (not yet installed)

### Key Routes

- `/library` — Content library, paste URLs to add sources (authenticated)
- `/player/:id` — Karaoke player with transcript sync (authenticated)
- `/users/register`, `/users/log-in`, `/users/settings` — Auth pages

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
