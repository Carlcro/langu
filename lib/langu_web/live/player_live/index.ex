defmodule LanguWeb.PlayerLive.Index do
  use LanguWeb, :live_view

  alias Langu.Content
  alias Langu.Content.{YouTube, Podcast, RSS, LevelDetector, ContentWorker, Progress}

  @code_to_name %{"fr" => "French", "es" => "Spanish", "de" => "German", "en" => "English", "it" => "Italian", "pt" => "Portuguese"}
  @ai_levels ~w(A1 A2 B1 B2 C1 C2)
  @ai_content_types [
    {"Dialogue", "dialogue", "hero-chat-bubble-left-right-solid", "Two people talking"},
    {"Interview", "interview", "hero-microphone-solid", "Host meets guest"},
    {"Debate", "debate", "hero-scale-solid", "Opposing views"},
    {"Story", "story", "hero-book-open-solid", "A short narrative"},
    {"News", "news", "hero-newspaper-solid", "Breaking story"},
    {"Monologue", "monologue", "hero-user-solid", "One voice explains"}
  ]

  def mount(_params, _session, socket) do
    lang = socket.assigns.current_scope.learning_language
    lang_name = @code_to_name[lang] || "French"
    sources = Content.list_all_sources(%{language: lang})

    # Subscribe to library updates so new content appears automatically
    if connected?(socket) do
      user_id = socket.assigns.current_scope.user.id
      Progress.subscribe_library(user_id)
    end

    {:ok,
     socket
     |> assign(
       sources: sources,
       url_form: to_form(%{"url" => ""}),
       loading: false,
       page_title: "Library",
       feed_episodes: nil,
       feed_url: nil,
       filter_level: nil,
       filter_type: nil,
       filter_language: lang,
       ai_form: to_form(%{
         "topic" => "",
         "level" => "A2",
         "content_type" => "dialogue",
         "language" => lang_name,
         "lang_code" => lang,
         "grammar_focus" => ""
       }),
       ai_levels: @ai_levels,
       ai_content_types: @ai_content_types
     )
     |> allow_upload(:audio_file,
       accept: ~w(audio/*),
       max_entries: 1,
       max_file_size: 200 * 1024 * 1024
     )}
  end

  # --- Filters ---

  def handle_event("filter_level", %{"level" => level}, socket) do
    level = if level == "", do: nil, else: level
    filters = %{level: level, type: socket.assigns.filter_type, language: socket.assigns.filter_language}
    sources = Content.list_all_sources(filters)
    {:noreply, assign(socket, sources: sources, filter_level: level)}
  end

  def handle_event("filter_type", %{"type" => type}, socket) do
    type = if type == "", do: nil, else: type
    filters = %{level: socket.assigns.filter_level, type: type, language: socket.assigns.filter_language}
    sources = Content.list_all_sources(filters)
    {:noreply, assign(socket, sources: sources, filter_type: type)}
  end


  # --- AI generation ---

  def handle_event("validate_ai", params, socket) do
    params =
      params
      |> Map.put("language", socket.assigns.ai_form[:language].value)
      |> Map.put("lang_code", socket.assigns.ai_form[:lang_code].value)

    {:noreply, assign(socket, ai_form: to_form(params))}
  end

  def handle_event("generate_ai", params, socket) do
    user = socket.assigns.current_scope.user
    ContentWorker.generate_ai(user, params)

    {:noreply,
     socket
     |> put_flash(:info, "Generating content — it will appear in your library shortly.")
     |> push_event("js-hide", %{id: "add-content-panel"})}
  end


  # --- URL submission ---

  def handle_event("submit_url", %{"url" => url}, socket) do
    user = socket.assigns.current_scope.user
    type = detect_type(url)

    case type do
      nil ->
        {:noreply, put_flash(socket, :error, "Please enter a valid YouTube or audio URL.")}

      "youtube" ->
        case Content.get_source_by_url(url) do
          nil ->
            ContentWorker.process_youtube(user, url)

            {:noreply,
             socket
             |> put_flash(:info, "Processing video — it will appear in your library shortly.")
             |> push_event("js-hide", %{id: "add-content-panel"})}

          existing ->
            {:noreply, push_navigate(socket, to: ~p"/player/#{existing.id}")}
        end

      "podcast" ->
        case Content.get_source_by_url(url) do
          nil ->
            ContentWorker.process_podcast(user, url)

            {:noreply,
             socket
             |> put_flash(:info, "Processing audio — it will appear in your library shortly.")
             |> push_event("js-hide", %{id: "add-content-panel"})}

          existing ->
            {:noreply, push_navigate(socket, to: ~p"/player/#{existing.id}")}
        end

      "rss" ->
        socket = assign(socket, loading: true)
        send(self(), {:fetch_rss, url})
        {:noreply, socket}
    end
  end

  def handle_event("pick_episode", %{"url" => audio_url, "title" => title}, socket) do
    user = socket.assigns.current_scope.user

    case Content.get_source_by_url(audio_url) do
      nil ->
        ContentWorker.process_podcast(user, audio_url, title)
        {:noreply,
         socket
         |> assign(feed_episodes: nil)
         |> put_flash(:info, "Processing \"#{title}\" in the background...")}

      existing ->
        {:noreply,
         socket
         |> assign(feed_episodes: nil)
         |> push_navigate(to: ~p"/player/#{existing.id}")}
    end
  end

  def handle_event("close_feed", _params, socket) do
    {:noreply, assign(socket, feed_episodes: nil, feed_url: nil)}
  end


  # --- File upload ---

  def handle_event("validate_upload", _params, socket) do
    {:noreply, socket}
  end

  def handle_event("upload_audio", _params, socket) do
    user = socket.assigns.current_scope.user

    consumed =
      consume_uploaded_entries(socket, :audio_file, fn %{path: tmp_path}, entry ->
        ext = Path.extname(entry.client_name) |> String.trim_leading(".")
        ext = if ext in ~w(mp3 m4a wav ogg flac webm), do: ext, else: "mp3"
        title = Path.rootname(entry.client_name)

        {:ok, source} =
          Content.create_source(user, %{
            url: "upload://#{entry.client_name}",
            type: "podcast",
            title: title
          })

        dest = Podcast.audio_dest_path(source.id, ext)
        File.cp!(tmp_path, dest)
        audio_url = Podcast.audio_url_path(source.id, ext)
        Content.update_source(source, %{audio_url: audio_url})

        {:ok, {source.id, dest}}
      end)

    case consumed do
      [{source_id, audio_path}] ->
        socket = assign(socket, loading: true)
        send(self(), {:transcribe_upload, source_id, audio_path})
        {:noreply, socket}

      _ ->
        {:noreply, put_flash(socket, :error, "Upload failed.")}
    end
  end

  # --- Async handlers ---

  def handle_info({:fetch_youtube, url, user}, socket) do
    video_id = YouTube.extract_video_id(url)

    case YouTube.fetch_video_with_captions(video_id) do
      {:ok, %{segments: []}} ->
        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "No captions found for this video.")}

      {:ok, info} ->
        {:ok, source} =
          Content.create_source(user, %{
            url: url,
            type: "youtube",
            title: info.title,
            duration: info.duration,
            language: info.language
          })

        {:ok, transcript} =
          Content.create_transcript(source, %{
            language: info.language,
            status: "completed"
          })

        Content.insert_segments(transcript, info.segments)
        detect_and_set_level(source, info.segments)

        {:noreply,
         socket
         |> assign(loading: false)
         |> push_navigate(to: ~p"/player/#{source.id}")}

      {:error, reason} ->
        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "Failed to fetch video: #{reason}")}
    end
  end

  def handle_info({:fetch_rss, url}, socket) do
    case RSS.fetch_episodes(url) do
      {:ok, episodes} ->
        {:noreply,
         socket
         |> assign(loading: false, feed_episodes: episodes, feed_url: url)}

      {:error, reason} ->
        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "Failed to load feed: #{reason}")}
    end
  end

  def handle_info({:fetch_podcast_episode, audio_url, title, user}, socket) do
    {:ok, source} =
      Content.create_source(user, %{url: audio_url, type: "podcast", title: title})

    ext =
      audio_url
      |> URI.parse()
      |> Map.get(:path, "")
      |> Path.extname()
      |> String.trim_leading(".")

    ext = if ext in ~w(mp3 m4a wav ogg flac webm), do: ext, else: "mp3"
    dest = Podcast.audio_dest_path(source.id, ext)

    case Podcast.fetch_and_transcribe(audio_url, dest) do
      {:ok, info} ->
        audio_url_path = Podcast.audio_url_path(source.id, ext)

        Content.update_source(source, %{
          title: title || info.title,
          audio_url: audio_url_path,
          language: info.language
        })

        {:ok, transcript} =
          Content.create_transcript(source, %{
            language: info.language || "en",
            status: "completed"
          })

        Content.insert_segments(transcript, info.segments)
        detect_and_set_level(source, info.segments)

        {:noreply,
         socket
         |> assign(loading: false)
         |> push_navigate(to: ~p"/player/#{source.id}")}

      {:error, reason} ->
        Content.delete_source(source)

        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "Failed to process episode: #{reason}")}
    end
  end

  def handle_info({:fetch_podcast, url, user}, socket) do
    {:ok, source} = Content.create_source(user, %{url: url, type: "podcast"})

    ext =
      url
      |> URI.parse()
      |> Map.get(:path, "")
      |> Path.extname()
      |> String.trim_leading(".")

    ext = if ext in ~w(mp3 m4a wav ogg flac webm), do: ext, else: "mp3"
    dest = Podcast.audio_dest_path(source.id, ext)

    case Podcast.fetch_and_transcribe(url, dest) do
      {:ok, info} ->
        audio_url = Podcast.audio_url_path(source.id, ext)

        Content.update_source(source, %{
          title: info.title,
          audio_url: audio_url,
          language: info.language
        })

        {:ok, transcript} =
          Content.create_transcript(source, %{
            language: info.language || "en",
            status: "completed"
          })

        Content.insert_segments(transcript, info.segments)
        detect_and_set_level(source, info.segments)

        {:noreply,
         socket
         |> assign(loading: false)
         |> push_navigate(to: ~p"/player/#{source.id}")}

      {:error, reason} ->
        Content.delete_source(source)

        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "Failed to process podcast: #{reason}")}
    end
  end

  def handle_info({:transcribe_upload, source_id, audio_path}, socket) do
    source = Content.get_source!(source_id)

    case Podcast.process_upload(audio_path) do
      {:ok, info} ->
        if info.language, do: Content.update_source(source, %{language: info.language})

        {:ok, transcript} =
          Content.create_transcript(source, %{
            language: info.language || "en",
            status: "completed"
          })

        Content.insert_segments(transcript, info.segments)
        detect_and_set_level(source, info.segments)

        {:noreply,
         socket
         |> assign(loading: false)
         |> push_navigate(to: ~p"/player/#{source.id}")}

      {:error, reason} ->
        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "Transcription failed: #{reason}")}
    end
  end

  # --- Library auto-refresh when content is added ---

  def handle_info(:library_updated, socket) do
    filters = %{
      level: socket.assigns.filter_level,
      type: socket.assigns.filter_type,
      language: socket.assigns.filter_language
    }

    sources = Content.list_all_sources(filters)
    {:noreply, assign(socket, sources: sources)}
  end

  # --- Helpers ---

  defp detect_and_set_level(source, segments) do
    case LevelDetector.detect(segments) do
      {:ok, level} -> Content.update_source(source, %{level: level})
      {:error, _} -> :ok
    end
  end

  defp detect_type(url) do
    cond do
      String.contains?(url, "youtube.com") or String.contains?(url, "youtu.be") ->
        "youtube"

      String.match?(url, ~r/\.(mp3|m4a|wav|ogg|flac|webm)(\?.*)?$/i) ->
        "podcast"

      RSS.rss_feed?(url) ->
        "rss"

      String.contains?(url, "podcast") or String.contains?(url, "anchor.fm") or
          String.contains?(url, "podcasts.apple.com") or String.contains?(url, "podbean") ->
        "podcast"

      true ->
        nil
    end
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} bg_tasks={@bg_tasks} max_width="max-w-6xl">
      <div class="space-y-8">
        <%!-- Page header --%>
        <div class="flex flex-col sm:flex-row sm:items-end justify-between gap-4">
          <div>
            <h1 class="font-display text-3xl font-bold tracking-tight">Library</h1>
            <p class="text-base-content/40 text-sm mt-1">Explore content at your level</p>
          </div>
          <button
            phx-click={JS.toggle(to: "#add-content-panel")}
            class="btn btn-primary btn-sm gap-1.5 shadow-sm shadow-primary/15"
          >
            <.icon name="hero-plus" class="size-4" /> Add Content
          </button>
        </div>

        <%!-- Add Content Form (collapsible) --%>
        <div id="add-content-panel" style="display: none;" class="rounded-2xl bg-base-200 border border-base-300 p-6 space-y-6 animate-slide-open stagger-children">
          <div class="flex items-center justify-between">
            <h3 class="font-display text-lg font-semibold">Add Content</h3>
            <button phx-click={JS.hide(to: "#add-content-panel")} class="btn btn-ghost btn-xs">
              <.icon name="hero-x-mark" class="size-4" />
            </button>
          </div>

          <%!-- Tab switcher --%>
          <div class="flex gap-1 bg-base-300/50 rounded-lg p-1">
            <button
              id="tab-btn-import"
              phx-click={
                JS.show(to: "#tab-import")
                |> JS.hide(to: "#tab-generate")
                |> JS.add_class("btn-active", to: "#tab-btn-import")
                |> JS.remove_class("btn-active", to: "#tab-btn-generate")
              }
              class="flex-1 btn btn-sm gap-1.5 btn-active"
            >
              <.icon name="hero-arrow-down-tray" class="size-4" /> Import
            </button>
            <button
              id="tab-btn-generate"
              phx-click={
                JS.show(to: "#tab-generate")
                |> JS.hide(to: "#tab-import")
                |> JS.add_class("btn-active", to: "#tab-btn-generate")
                |> JS.remove_class("btn-active", to: "#tab-btn-import")
              }
              class="flex-1 btn btn-sm gap-1.5"
            >
              <.icon name="hero-sparkles-solid" class="size-4" /> Generate with AI
            </button>
          </div>

          <%!-- Import tab --%>
          <div id="tab-import" class="space-y-6">
            <%!-- URL input --%>
            <div class="space-y-2">
              <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Paste a link</label>
              <.form for={@url_form} phx-submit="submit_url" class="flex gap-2">
                <input
                  type="url"
                  name="url"
                  value={@url_form[:url].value}
                  placeholder="YouTube URL, podcast MP3, or RSS feed..."
                  class="input input-bordered flex-1 focus:border-primary"
                  disabled={@loading}
                  required
                />
                <button type="submit" class="btn btn-primary btn-sm gap-1.5" disabled={@loading}>
                  <%= if @loading do %>
                    <span class="loading loading-spinner loading-sm"></span>
                  <% else %>
                    <.icon name="hero-arrow-right" class="size-4" />
                  <% end %>
                  Go
                </button>
              </.form>
              <div class="flex gap-4 text-xs text-base-content/30 pt-0.5">
                <span class="flex items-center gap-1">
                  <.icon name="hero-play-solid" class="size-3 text-error/50" /> YouTube
                </span>
                <span class="flex items-center gap-1">
                  <.icon name="hero-microphone-solid" class="size-3 text-info/50" /> Podcast / MP3
                </span>
                <span class="flex items-center gap-1">
                  <.icon name="hero-rss-solid" class="size-3 text-accent/50" /> RSS Feed
                </span>
              </div>
            </div>

            <%!-- Divider --%>
            <div class="flex items-center gap-3">
              <div class="flex-1 h-px bg-base-300"></div>
              <span class="text-xs text-base-content/20 font-medium">or</span>
              <div class="flex-1 h-px bg-base-300"></div>
            </div>

            <%!-- File upload --%>
            <form phx-submit="upload_audio" phx-change="validate_upload">
              <div class="space-y-2">
                <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Upload audio</label>
                <div class="dropzone-idle rounded-xl border-2 border-dashed border-base-300 hover:border-primary/30 transition-colors p-6 text-center space-y-3 cursor-pointer">
                  <div class="dropzone-icon w-10 h-10 rounded-xl bg-secondary/10 flex items-center justify-center mx-auto">
                    <.icon name="hero-arrow-up-tray" class="size-5 text-secondary" />
                  </div>
                  <div>
                    <p class="text-sm text-base-content/60 font-medium">Drop an audio file here</p>
                    <p class="text-xs text-base-content/30 mt-0.5">MP3, M4A, WAV, OGG, FLAC, or WebM &middot; up to 200MB</p>
                  </div>
                  <.live_file_input upload={@uploads.audio_file} class="file-input file-input-bordered file-input-sm w-full max-w-xs" />

                  <%= for entry <- @uploads.audio_file.entries do %>
                    <div class="flex items-center gap-3 justify-center bg-base-100 rounded-lg p-2.5">
                      <.icon name="hero-musical-note" class="size-4 text-primary" />
                      <span class="text-sm font-medium truncate max-w-[200px]">{entry.client_name}</span>
                      <progress class="progress progress-primary w-28" value={entry.progress} max="100">
                        {entry.progress}%
                      </progress>
                    </div>
                    <%= for err <- upload_errors(@uploads.audio_file, entry) do %>
                      <p class="text-error text-sm">{upload_error_to_string(err)}</p>
                    <% end %>
                  <% end %>
                </div>
              </div>

              <button
                :if={@uploads.audio_file.entries != []}
                type="submit"
                class="btn btn-secondary btn-sm gap-1.5 mt-3"
                disabled={@loading}
              >
                <%= if @loading do %>
                  <span class="loading loading-spinner loading-sm"></span>
                <% else %>
                  <.icon name="hero-sparkles-solid" class="size-4" />
                <% end %>
                Transcribe
              </button>
            </form>
          </div>

          <%!-- Generate with AI tab --%>
          <div id="tab-generate" style="display: none;">
            <.form for={@ai_form} phx-submit="generate_ai" phx-change="validate_ai" class="space-y-6">
              <%!-- Content Type --%>
              <div class="space-y-2.5">
                <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">What kind of content?</label>
                <div class="grid grid-cols-3 sm:grid-cols-6 gap-2">
                  <label
                    :for={{label, value, icon, _desc} <- @ai_content_types}
                    class="radio-pill radio-pill-primary relative flex flex-col items-center gap-1.5 rounded-xl border border-base-300 p-3 cursor-pointer text-base-content/50 hover:border-primary/30 hover:text-base-content/70"
                  >
                    <input type="radio" name="content_type" value={value} checked={@ai_form[:content_type].value == value} class="hidden" />
                    <.icon name={icon} class="size-5" />
                    <span class="text-xs font-medium text-center leading-tight">{label}</span>
                  </label>
                </div>
              </div>

              <%!-- Topic --%>
              <div class="space-y-2">
                <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Topic</label>
                <input
                  type="text"
                  name="topic"
                  value={@ai_form[:topic].value}
                  placeholder={ai_topic_placeholder(@ai_form[:content_type].value)}
                  class="input input-bordered w-full focus:border-primary"
                  required
                />
              </div>

              <%!-- Level --%>
              <div class="space-y-2.5">
                <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Level</label>
                <div class="flex gap-1.5">
                  <label
                    :for={level <- @ai_levels}
                    class={[
                      "radio-pill flex-1 text-center py-2 rounded-lg text-sm font-medium cursor-pointer border border-base-300 text-base-content/40 hover:border-base-content/20",
                      ai_level_pill_class(level)
                    ]}
                  >
                    <input type="radio" name="level" value={level} checked={@ai_form[:level].value == level} class="hidden" />
                    {level}
                  </label>
                </div>
              </div>

              <input type="hidden" name="language" value={@ai_form[:language].value} />
              <input type="hidden" name="lang_code" value={@ai_form[:lang_code].value} />

              <%!-- Grammar Focus --%>
              <div class="space-y-2">
                <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Grammar focus <span class="normal-case text-base-content/20">(optional)</span></label>
                <input
                  type="text"
                  name="grammar_focus"
                  value={@ai_form[:grammar_focus].value}
                  placeholder="e.g. passé composé, subjunctive, reflexive verbs..."
                  class="input input-bordered w-full focus:border-primary"
                />
                <p class="text-xs text-base-content/20">The AI will naturally incorporate this grammar into the content</p>
              </div>

              <%!-- Generate button --%>
              <button type="submit" class="btn btn-primary w-full gap-2 shadow-sm shadow-primary/15">
                <.icon name="hero-sparkles-solid" class="size-5" />
                Generate content
              </button>
            </.form>
          </div>
        </div>

        <%!-- RSS Episode Picker --%>
        <div :if={@feed_episodes} class="rounded-2xl bg-base-200 border border-base-300/50 p-6 space-y-4">
          <div class="flex justify-between items-center">
            <h2 class="font-display text-lg font-semibold">Pick an episode</h2>
            <button phx-click="close_feed" class="btn btn-ghost btn-sm">Close</button>
          </div>
          <div class="max-h-96 overflow-y-auto space-y-2">
            <button
              :for={ep <- @feed_episodes}
              phx-click="pick_episode"
              phx-value-url={ep.audio_url}
              phx-value-title={ep.title}
              class="w-full text-left rounded-xl bg-base-100 border border-base-300/40 p-3.5 hover:border-primary/30 transition-colors cursor-pointer"
              disabled={@loading}
            >
              <p class="font-medium text-sm">{ep.title}</p>
              <p class="text-xs text-base-content/40 mt-1">
                {ep.published}
                <span :if={ep.duration}> &middot; {ep.duration}</span>
              </p>
            </button>
          </div>
        </div>

        <%!-- Filters --%>
        <div class="flex flex-wrap gap-4 items-center">
          <%!-- Level Filter --%>
          <div class="flex gap-1 items-center">
            <span class="text-xs text-base-content/40 mr-1 font-medium uppercase tracking-wider">Level</span>
            <button
              phx-click="filter_level"
              phx-value-level=""
              class={["btn btn-xs", !@filter_level && "btn-active"]}
            >
              All
            </button>
            <button
              :for={level <- ~w(A1 A2 B1 B2 C1 C2)}
              phx-click="filter_level"
              phx-value-level={level}
              class={["btn btn-xs", @filter_level == level && "btn-active", level_color(level)]}
            >
              {level}
            </button>
          </div>

          <div class="w-px h-5 bg-base-300 hidden sm:block"></div>

          <%!-- Type Filter --%>
          <div class="flex gap-1 items-center">
            <span class="text-xs text-base-content/40 mr-1 font-medium uppercase tracking-wider">Type</span>
            <button
              phx-click="filter_type"
              phx-value-type=""
              class={["btn btn-xs", !@filter_type && "btn-active"]}
            >
              All
            </button>
            <button
              phx-click="filter_type"
              phx-value-type="youtube"
              class={["btn btn-xs gap-1", @filter_type == "youtube" && "btn-active"]}
            >
              <.icon name="hero-play-solid" class="size-3 text-error" /> YouTube
            </button>
            <button
              phx-click="filter_type"
              phx-value-type="podcast"
              class={["btn btn-xs gap-1", @filter_type == "podcast" && "btn-active"]}
            >
              <.icon name="hero-microphone-solid" class="size-3 text-info" /> Podcast
            </button>
            <button
              phx-click="filter_type"
              phx-value-type="ai"
              class={["btn btn-xs gap-1", @filter_type == "ai" && "btn-active"]}
            >
              <.icon name="hero-sparkles-solid" class="size-3 text-secondary" /> AI
            </button>
          </div>
        </div>

        <%!-- Empty state --%>
        <div :if={@sources == []} class="text-center py-20">
          <div class="w-16 h-16 rounded-2xl bg-primary/10 flex items-center justify-center mx-auto mb-4">
            <.icon name="hero-magnifying-glass" class="size-8 text-primary/50" />
          </div>
          <p class="font-display text-xl font-semibold text-base-content/60">No content found</p>
          <p class="text-sm text-base-content/30 mt-2 max-w-xs mx-auto">
            Try a different filter or add some content to get started
          </p>
        </div>

        <%!-- Content grouped by level --%>
        <div :if={@sources != []} class="space-y-10">
          <section :for={{level, sources} <- group_by_level(@sources)}>
            <%!-- Level section header --%>
            <div class={["border-l-4 pl-4 mb-5", level_accent(level)]}>
              <div class="flex items-center gap-2.5">
                <span :if={level} class={["badge badge-sm font-bold", level_color(level)]}>
                  {level}
                </span>
                <h2 class="font-display text-xl font-semibold">{level_label(level)}</h2>
                <span class="text-xs text-base-content/30 tabular-nums">
                  {length(sources)} {if length(sources) == 1, do: "item", else: "items"}
                </span>
              </div>
              <p class="text-sm text-base-content/30 mt-0.5 pl-0.5">{level_hint(level)}</p>
            </div>

            <%!-- Cards grid --%>
            <div class="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
              <.link
                :for={source <- sources}
                navigate={~p"/player/#{source.id}"}
                class="group relative rounded-xl bg-base-100 border border-base-300 p-5 space-y-3 hover:border-primary/40 hover:shadow-lg hover:shadow-base-content/8 transition-all duration-300 ease-out"
              >
                  <%!-- Type + duration row --%>
                  <div class="flex items-center gap-2.5">
                    <div class={["w-8 h-8 rounded-lg flex items-center justify-center shrink-0 transition-transform duration-300 group-hover:scale-110", type_accent(source.type)]}>
                      <.icon name={type_icon(source.type)} class="size-4" />
                    </div>
                    <span class="text-xs text-base-content/60 font-semibold capitalize tracking-wide">
                      {if source.type == "ai", do: "AI Generated", else: source.type}
                    </span>
                    <span :if={source.duration} class="text-xs text-base-content/50 ml-auto tabular-nums font-medium">
                      {format_duration(source.duration)}
                    </span>
                  </div>

                  <%!-- Title --%>
                  <div class="min-h-[2.5rem]">
                    <p class="font-display font-semibold text-base leading-snug line-clamp-2 text-base-content group-hover:text-primary transition-colors duration-300">
                      {source.title || source.url}
                    </p>
                  </div>

                <%!-- Language pill --%>
                <div :if={source.language} class="pt-1">
                  <span class="text-[0.65rem] font-bold uppercase tracking-widest text-base-content/50 bg-base-200 px-2.5 py-1 rounded-full">
                    {source.language}
                  </span>
                </div>
              </.link>
            </div>
          </section>
        </div>
      </div>
    </Layouts.app>
    """
  end

  defp level_color("A1"), do: "badge-success"
  defp level_color("A2"), do: "badge-success badge-outline"
  defp level_color("B1"), do: "badge-warning"
  defp level_color("B2"), do: "badge-warning badge-outline"
  defp level_color("C1"), do: "badge-error"
  defp level_color("C2"), do: "badge-error badge-outline"
  defp level_color(_), do: ""

  defp level_label("A1"), do: "Beginner"
  defp level_label("A2"), do: "Elementary"
  defp level_label("B1"), do: "Intermediate"
  defp level_label("B2"), do: "Upper Intermediate"
  defp level_label("C1"), do: "Advanced"
  defp level_label("C2"), do: "Mastery"
  defp level_label(_), do: "Ungraded"

  defp level_hint("A1"), do: "Just getting started — simple words and phrases"
  defp level_hint("A2"), do: "Basic conversations and everyday topics"
  defp level_hint("B1"), do: "Comfortable with familiar topics and opinions"
  defp level_hint("B2"), do: "Complex ideas and abstract discussions"
  defp level_hint("C1"), do: "Nuanced expression and implicit meaning"
  defp level_hint("C2"), do: "Near-native fluency and subtlety"
  defp level_hint(_), do: "Level not yet detected"

  defp level_accent("A1"), do: "border-l-success"
  defp level_accent("A2"), do: "border-l-success"
  defp level_accent("B1"), do: "border-l-warning"
  defp level_accent("B2"), do: "border-l-warning"
  defp level_accent("C1"), do: "border-l-error"
  defp level_accent("C2"), do: "border-l-error"
  defp level_accent(_), do: "border-l-base-content/20"

  defp type_icon("youtube"), do: "hero-play-solid"
  defp type_icon("podcast"), do: "hero-microphone-solid"
  defp type_icon("ai"), do: "hero-sparkles-solid"
  defp type_icon(_), do: "hero-document-solid"

  defp type_accent("youtube"), do: "text-error bg-error/10"
  defp type_accent("podcast"), do: "text-info bg-info/10"
  defp type_accent("ai"), do: "text-secondary bg-secondary/10"
  defp type_accent(_), do: "text-base-content/40 bg-base-300"


  defp group_by_level(sources) do
    grouped = Enum.group_by(sources, & &1.level)

    ordered =
      for level <- ~w(A1 A2 B1 B2 C1 C2), Map.has_key?(grouped, level) do
        {level, Map.get(grouped, level)}
      end

    case Map.get(grouped, nil) do
      nil -> ordered
      ungraded -> ordered ++ [{nil, ungraded}]
    end
  end

  defp format_duration(nil), do: ""
  defp format_duration(seconds) when is_integer(seconds) do
    mins = div(seconds, 60)
    secs = rem(seconds, 60)
    "#{mins}:#{String.pad_leading(Integer.to_string(secs), 2, "0")}"
  end

  defp upload_error_to_string(:too_large), do: "File is too large (max 200MB)"
  defp upload_error_to_string(:not_accepted), do: "Invalid file type"
  defp upload_error_to_string(:too_many_files), do: "Only one file at a time"
  defp upload_error_to_string(err), do: inspect(err)

  # --- AI form helpers ---

  defp ai_level_pill_class(level) when level in ~w(A1 A2), do: "radio-pill-success"
  defp ai_level_pill_class(level) when level in ~w(B1 B2), do: "radio-pill-warning"
  defp ai_level_pill_class(_), do: "radio-pill-error"

  defp ai_topic_placeholder("dialogue"), do: "e.g. ordering coffee, weekend plans..."
  defp ai_topic_placeholder("interview"), do: "e.g. a chef talks about French cuisine..."
  defp ai_topic_placeholder("debate"), do: "e.g. is social media good or bad?..."
  defp ai_topic_placeholder("story"), do: "e.g. a cat's adventure in Paris..."
  defp ai_topic_placeholder("news"), do: "e.g. a new museum opening, a sports event..."
  defp ai_topic_placeholder("monologue"), do: "e.g. how to make crêpes, travel tips for Lyon..."
  defp ai_topic_placeholder(_), do: "e.g. ordering coffee..."
end
