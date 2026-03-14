defmodule LanguWeb.PlayerLive.Index do
  use LanguWeb, :live_view

  alias Langu.Content
  alias Langu.Content.YouTube

  def mount(_params, _session, socket) do
    sources = Content.list_sources(socket.assigns.current_scope.user.id)

    {:ok,
     assign(socket,
       sources: sources,
       url_form: to_form(%{"url" => ""}),
       loading: false,
       page_title: "Library"
     )}
  end

  def handle_event("submit_url", %{"url" => url}, socket) do
    user = socket.assigns.current_scope.user
    type = detect_type(url)

    case type do
      nil ->
        {:noreply, put_flash(socket, :error, "Please enter a valid YouTube or podcast URL.")}

      "youtube" ->
        case Content.get_source_by_url(url) do
          nil ->
            socket = assign(socket, loading: true)
            send(self(), {:fetch_youtube, url, user})
            {:noreply, socket}

          existing ->
            {:noreply, push_navigate(socket, to: ~p"/player/#{existing.id}")}
        end

      type ->
        case Content.get_source_by_url(url) do
          nil ->
            {:ok, source} = Content.create_source(user, %{url: url, type: type})
            {:noreply, push_navigate(socket, to: ~p"/player/#{source.id}")}

          existing ->
            {:noreply, push_navigate(socket, to: ~p"/player/#{existing.id}")}
        end
    end
  end

  def handle_info({:fetch_youtube, url, user}, socket) do
    video_id = YouTube.extract_video_id(url)

    with {:ok, info} <- YouTube.fetch_video_info(video_id),
         track when not is_nil(track) <- YouTube.pick_caption_track(info.caption_tracks),
         {:ok, segments_data} <- YouTube.fetch_captions(track.base_url) do
      {:ok, source} =
        Content.create_source(user, %{
          url: url,
          type: "youtube",
          title: info.title,
          duration: info.duration,
          language: track.language_code
        })

      {:ok, transcript} =
        Content.create_transcript(source, %{
          language: track.language_code,
          status: "completed"
        })

      Content.insert_segments(transcript, segments_data)

      {:noreply,
       socket
       |> assign(loading: false)
       |> push_navigate(to: ~p"/player/#{source.id}")}
    else
      nil ->
        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "No captions found for this video.")}

      {:error, reason} ->
        {:noreply,
         socket
         |> assign(loading: false)
         |> put_flash(:error, "Failed to fetch video: #{reason}")}
    end
  end

  defp detect_type(url) do
    cond do
      String.contains?(url, "youtube.com") or String.contains?(url, "youtu.be") -> "youtube"
      String.ends_with?(url, ".mp3") or String.contains?(url, "podcast") -> "podcast"
      true -> nil
    end
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="space-y-8">
        <.header>
          Library
          <:subtitle>Paste a YouTube or podcast URL to start learning</:subtitle>
        </.header>

        <%!-- URL Input --%>
        <.form for={@url_form} phx-submit="submit_url" class="flex gap-2">
          <input
            type="url"
            name="url"
            value={@url_form[:url].value}
            placeholder="https://youtube.com/watch?v=..."
            class="input input-bordered flex-1"
            disabled={@loading}
            required
          />
          <button type="submit" class="btn btn-primary" disabled={@loading}>
            <%= if @loading do %>
              <span class="loading loading-spinner loading-sm"></span> Fetching...
            <% else %>
              <.icon name="hero-play" class="size-5" /> Open
            <% end %>
          </button>
        </.form>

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
end
