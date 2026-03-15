defmodule LanguWeb.PlayerLive.Index do
  use LanguWeb, :live_view

  alias Langu.Content
  alias Langu.Content.YouTube
  alias Langu.Content.Podcast
  alias Langu.Content.RSS

  def mount(_params, _session, socket) do
    sources = Content.list_sources(socket.assigns.current_scope.user.id)

    {:ok,
     socket
     |> assign(
       sources: sources,
       url_form: to_form(%{"url" => ""}),
       loading: false,
       page_title: "Library",
       feed_episodes: nil,
       feed_url: nil
     )
     |> allow_upload(:audio_file,
       accept: ~w(audio/*),
       max_entries: 1,
       max_file_size: 40 * 1024 * 1024
     )}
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
            socket = assign(socket, loading: true)
            send(self(), {:fetch_youtube, url, user})
            {:noreply, socket}

          existing ->
            {:noreply, push_navigate(socket, to: ~p"/player/#{existing.id}")}
        end

      "podcast" ->
        case Content.get_source_by_url(url) do
          nil ->
            socket = assign(socket, loading: true)
            send(self(), {:fetch_podcast, url, user})
            {:noreply, socket}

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
        socket = assign(socket, loading: true, feed_episodes: nil)
        send(self(), {:fetch_podcast_episode, audio_url, title, user})
        {:noreply, socket}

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
      <div class="space-y-8">
        <.header>
          Library
          <:subtitle>Paste a YouTube URL, podcast MP3 URL, RSS feed, or upload an audio file</:subtitle>
        </.header>

        <%!-- URL Input --%>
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
          <button type="submit" class="btn btn-primary" disabled={@loading}>
            <%= if @loading do %>
              <span class="loading loading-spinner loading-sm"></span> Processing...
            <% else %>
              <.icon name="hero-play" class="size-5" /> Open
            <% end %>
          </button>
        </.form>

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

        <%!-- File Upload --%>
        <form phx-submit="upload_audio" phx-change="validate_upload">
          <div class="border-2 border-dashed border-base-300 rounded-lg p-6 text-center space-y-3">
            <p class="text-base-content/60">Or upload an audio file (MP3, M4A, WAV, OGG — max 25MB)</p>
            <.live_file_input upload={@uploads.audio_file} class="file-input file-input-bordered w-full max-w-xs" />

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
                <span class="loading loading-spinner loading-sm"></span> Transcribing...
              <% else %>
                <.icon name="hero-arrow-up-tray" class="size-4" /> Upload & Transcribe
              <% end %>
            </button>
          </div>
        </form>

        <%!-- Source List --%>
        <div :if={@sources != []} class="space-y-3">
          <h2 class="text-lg font-semibold">Recent</h2>
          <div class="grid gap-3">
            <.link
              :for={source <- @sources}
              navigate={~p"/player/#{source.id}"}
              class="card bg-base-200 p-4 hover:bg-base-300 transition-colors flex flex-row items-center gap-4"
            >
              <div class={[
                "badge",
                source.type == "youtube" && "badge-error",
                source.type == "podcast" && "badge-info"
              ]}>
                {source.type}
              </div>
              <div class="flex-1 min-w-0">
                <p class="font-medium truncate">{source.title || source.url}</p>
                <p class="text-sm text-base-content/50 truncate">{source.url}</p>
              </div>
            </.link>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  defp upload_error_to_string(:too_large), do: "File is too large (max 25MB)"
  defp upload_error_to_string(:not_accepted), do: "Invalid file type"
  defp upload_error_to_string(:too_many_files), do: "Only one file at a time"
  defp upload_error_to_string(err), do: inspect(err)
end
