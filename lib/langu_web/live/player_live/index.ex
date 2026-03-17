defmodule LanguWeb.PlayerLive.Index do
  use LanguWeb, :live_view

  alias Langu.Content
  alias Langu.Content.{YouTube, Podcast, RSS, LevelDetector, ContentWorker}

  def mount(_params, _session, socket) do
    sources = Content.list_all_sources()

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
       show_add_form: false,
       editing_title: nil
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
    sources = Content.list_all_sources(%{level: level, type: socket.assigns.filter_type})
    {:noreply, assign(socket, sources: sources, filter_level: level)}
  end

  def handle_event("filter_type", %{"type" => type}, socket) do
    type = if type == "", do: nil, else: type
    sources = Content.list_all_sources(%{level: socket.assigns.filter_level, type: type})
    {:noreply, assign(socket, sources: sources, filter_type: type)}
  end

  def handle_event("toggle_add_form", _params, socket) do
    {:noreply, assign(socket, show_add_form: !socket.assigns.show_add_form)}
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
             |> assign(show_add_form: false)
             |> put_flash(:info, "Processing YouTube video in the background...")}

          existing ->
            {:noreply, push_navigate(socket, to: ~p"/player/#{existing.id}")}
        end

      "podcast" ->
        case Content.get_source_by_url(url) do
          nil ->
            ContentWorker.process_podcast(user, url)
            {:noreply,
             socket
             |> assign(show_add_form: false)
             |> put_flash(:info, "Processing podcast in the background...")}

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

  # --- Title editing ---

  def handle_event("edit_title", %{"id" => id}, socket) do
    {:noreply, assign(socket, editing_title: String.to_integer(id))}
  end

  def handle_event("cancel_edit_title", _params, socket) do
    {:noreply, assign(socket, editing_title: nil)}
  end

  def handle_event("save_title", %{"source_id" => id, "title" => title}, socket) do
    source = Content.get_source!(String.to_integer(id))
    {:ok, _} = Content.update_source(source, %{title: String.trim(title)})
    sources = Content.list_all_sources()
    {:noreply, assign(socket, editing_title: nil, sources: sources)}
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
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="space-y-6">
        <div class="flex justify-between items-start">
          <.header>
            Library
            <:subtitle>Browse content by level or add your own</:subtitle>
          </.header>
          <button phx-click="toggle_add_form" class="btn btn-primary btn-sm">
            <.icon name="hero-plus" class="size-4" /> Add Content
          </button>
        </div>

        <%!-- Add Content Form (collapsible) --%>
        <div :if={@show_add_form} class="card bg-base-200 p-6 space-y-4">
          <h3 class="font-semibold">Add Content</h3>

          <.form for={@url_form} phx-submit="submit_url" class="flex gap-2">
            <input
              type="url"
              name="url"
              value={@url_form[:url].value}
              placeholder="YouTube URL, podcast MP3, or RSS feed URL"
              class="input input-bordered flex-1"
              disabled={@loading}
              required
            />
            <button type="submit" class="btn btn-primary btn-sm" disabled={@loading}>
              <%= if @loading do %>
                <span class="loading loading-spinner loading-sm"></span>
              <% else %>
                <.icon name="hero-play" class="size-4" />
              <% end %>
              Open
            </button>
          </.form>

          <form phx-submit="upload_audio" phx-change="validate_upload">
            <div class="border-2 border-dashed border-base-300 rounded-lg p-4 text-center space-y-3">
              <p class="text-sm text-base-content/60">Or upload an audio file (max 40MB)</p>
              <.live_file_input upload={@uploads.audio_file} class="file-input file-input-bordered file-input-sm w-full max-w-xs" />

              <%= for entry <- @uploads.audio_file.entries do %>
                <div class="flex items-center gap-2 justify-center">
                  <span class="text-sm">{entry.client_name}</span>
                  <progress class="progress progress-primary w-32" value={entry.progress} max="100">
                    {entry.progress}%
                  </progress>
                </div>
                <%= for err <- upload_errors(@uploads.audio_file, entry) do %>
                  <p class="text-error text-sm">{upload_error_to_string(err)}</p>
                <% end %>
              <% end %>

              <button
                type="submit"
                class="btn btn-secondary btn-sm"
                disabled={@loading or @uploads.audio_file.entries == []}
              >
                <%= if @loading do %>
                  <span class="loading loading-spinner loading-sm"></span>
                <% else %>
                  <.icon name="hero-arrow-up-tray" class="size-4" />
                <% end %>
                Upload & Transcribe
              </button>
            </div>
          </form>
        </div>

        <%!-- RSS Episode Picker --%>
        <div :if={@feed_episodes} class="card bg-base-200 p-6 space-y-4">
          <div class="flex justify-between items-center">
            <h2 class="text-lg font-semibold">Pick an episode</h2>
            <button phx-click="close_feed" class="btn btn-ghost btn-sm">Close</button>
          </div>
          <div class="max-h-96 overflow-y-auto space-y-2">
            <button
              :for={ep <- @feed_episodes}
              phx-click="pick_episode"
              phx-value-url={ep.audio_url}
              phx-value-title={ep.title}
              class="w-full text-left card bg-base-100 p-3 hover:bg-base-300 transition-colors cursor-pointer"
              disabled={@loading}
            >
              <p class="font-medium text-sm">{ep.title}</p>
              <p class="text-xs text-base-content/50 mt-1">
                {ep.published}
                <span :if={ep.duration}> · {ep.duration}</span>
              </p>
            </button>
          </div>
        </div>

        <%!-- Filters --%>
        <div class="flex flex-wrap gap-4 items-center">
          <%!-- Level Filter --%>
          <div class="flex gap-1 items-center">
            <span class="text-sm text-base-content/60 mr-1">Level:</span>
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

          <%!-- Type Filter --%>
          <div class="flex gap-1 items-center">
            <span class="text-sm text-base-content/60 mr-1">Type:</span>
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
              class={["btn btn-xs", @filter_type == "youtube" && "btn-active"]}
            >
              YouTube
            </button>
            <button
              phx-click="filter_type"
              phx-value-type="podcast"
              class={["btn btn-xs", @filter_type == "podcast" && "btn-active"]}
            >
              Podcast
            </button>
            <button
              phx-click="filter_type"
              phx-value-type="ai"
              class={["btn btn-xs", @filter_type == "ai" && "btn-active"]}
            >
              AI
            </button>
          </div>
        </div>

        <%!-- Content Grid --%>
        <div :if={@sources == []} class="text-center py-12 text-base-content/50">
          <p class="text-lg">No content found</p>
          <p class="text-sm mt-1">Try a different filter or add some content</p>
        </div>

        <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
          <.link
            :for={source <- @sources}
            navigate={~p"/player/#{source.id}"}
            class="card bg-base-200 p-4 hover:bg-base-300 transition-colors space-y-2 group"
          >
            <div class="flex items-center gap-2">
              <span :if={source.level} class={["badge badge-sm font-bold", level_color(source.level)]}>
                {source.level}
              </span>
              <span class={[
                "badge badge-sm",
                source.type == "youtube" && "badge-error",
                source.type == "podcast" && "badge-info",
                source.type == "ai" && "badge-secondary"
              ]}>
                {if source.type == "ai", do: "AI", else: source.type}
              </span>
              <span :if={source.duration} class="text-xs text-base-content/40 ml-auto">
                {format_duration(source.duration)}
              </span>
            </div>
            <div class="flex items-center gap-1">
              <%= if @editing_title == source.id do %>
                <form phx-submit="save_title" phx-click-away="cancel_edit_title" class="flex-1">
                  <input type="hidden" name="source_id" value={source.id} />
                  <input
                    type="text"
                    name="title"
                    value={source.title || ""}
                    class="input input-xs input-bordered w-full"
                    autofocus
                    phx-key="escape"
                    phx-keydown="cancel_edit_title"
                  />
                </form>
              <% else %>
                <p class="font-medium text-sm line-clamp-2 flex-1">{source.title || source.url}</p>
                <button
                  phx-click="edit_title"
                  phx-value-id={source.id}
                  class="btn btn-ghost btn-xs opacity-0 group-hover:opacity-100"
                  title="Edit title"
                >
                  <.icon name="hero-pencil-square" class="size-3.5" />
                </button>
              <% end %>
            </div>
            <p :if={source.user} class="text-xs text-base-content/40">
              Added by {source.user.email |> String.split("@") |> hd()}
            </p>
          </.link>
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
end
