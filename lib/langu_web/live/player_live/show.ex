defmodule LanguWeb.PlayerLive.Show do
  use LanguWeb, :live_view

  alias Langu.Content
  alias Langu.Content.YouTube

  @speeds [0.5, 0.75, 1.0, 1.25, 1.5]

  def mount(%{"id" => id}, _session, socket) do
    source = Content.get_source!(id)
    transcript = Content.get_transcript_for_source(source.id)

    segments =
      if transcript && transcript.status == "completed" do
        Content.list_segments(transcript.id)
      else
        []
      end

    video_id = if source.type == "youtube", do: YouTube.extract_video_id(source.url)

    socket =
      socket
      |> assign(
        source: source,
        transcript: transcript,
        segments: segments,
        active_index: nil,
        player_state: "idle",
        speed: 1.0,
        speeds: @speeds,
        highlight_mode: "word",
        page_title: source.title || "Player",
        video_id: video_id
      )

    socket =
      if connected?(socket) && video_id do
        push_event(socket, "load_video", %{video_id: video_id})
      else
        socket
      end

    {:ok, socket}
  end

  def handle_event("time_update", %{"time" => time}, socket) do
    active_index = find_active_segment(socket.assigns.segments, time)
    {:noreply, assign(socket, active_index: active_index)}
  end

  def handle_event("player_ready", %{"duration" => duration}, socket) do
    source = socket.assigns.source

    if is_nil(source.duration) do
      Content.get_source!(source.id)
      |> Ecto.Changeset.change(%{duration: round(duration)})
      |> Langu.Repo.update()
    end

    {:noreply, socket}
  end

  def handle_event("player_state", %{"state" => state}, socket) do
    {:noreply, assign(socket, player_state: state)}
  end

  def handle_event("seek_to", %{"time" => time}, socket) do
    {:noreply, push_event(socket, "seek", %{time: time})}
  end

  def handle_event("set_speed", %{"speed" => speed}, socket) do
    speed = String.to_float(speed)
    {:noreply, socket |> assign(speed: speed) |> push_event("set_speed", %{speed: speed})}
  end

  def handle_event("set_highlight_mode", %{"mode" => mode}, socket) do
    {:noreply, assign(socket, highlight_mode: mode)}
  end

  defp find_active_segment([], _time), do: nil

  defp find_active_segment(segments, time) do
    Enum.find_index(segments, fn seg ->
      time >= seg.start_time && time < seg.end_time
    end)
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="space-y-6">
        <%!-- Video Player --%>
        <div id="player-hook" phx-hook="Player" phx-update="ignore" class="aspect-video bg-base-300 rounded-lg overflow-hidden">
          <div id="yt-player"></div>
        </div>

        <%!-- Controls --%>
        <div class="flex items-center gap-4 flex-wrap">
          <%!-- Speed --%>
          <div class="flex items-center gap-2">
            <span class="text-sm font-medium">Speed:</span>
            <div class="join">
              <button
                :for={s <- @speeds}
                class={["join-item btn btn-sm", @speed == s && "btn-primary"]}
                phx-click="set_speed"
                phx-value-speed={Float.to_string(s)}
              >
                {s}x
              </button>
            </div>
          </div>

          <%!-- Highlight mode --%>
          <div class="flex items-center gap-2">
            <span class="text-sm font-medium">Highlight:</span>
            <div class="join">
              <button
                :for={mode <- ~w(word line off)}
                class={["join-item btn btn-sm", @highlight_mode == mode && "btn-primary"]}
                phx-click="set_highlight_mode"
                phx-value-mode={mode}
              >
                {String.capitalize(mode)}
              </button>
            </div>
          </div>
        </div>

        <%!-- Transcript --%>
        <div id="transcript" class="card bg-base-200 p-6 max-h-96 overflow-y-auto space-y-1">
          <%= if @segments == [] do %>
            <p class="text-base-content/50 text-center">
              <%= if @transcript && @transcript.status == "pending" do %>
                Transcript is being processed...
              <% else %>
                No transcript available yet.
              <% end %>
            </p>
          <% else %>
            <div class="flex flex-wrap gap-1">
              <span
                :for={{seg, idx} <- Enum.with_index(@segments)}
                id={"seg-#{idx}"}
                class={[
                  "cursor-pointer px-0.5 rounded transition-colors",
                  segment_class(@highlight_mode, @active_index, idx)
                ]}
                data-active={@active_index == idx}
                phx-click="seek_to"
                phx-value-time={seg.start_time}
              >
                {seg.text}
              </span>
            </div>
          <% end %>
        </div>
      </div>

    </Layouts.app>
    """
  end

  defp segment_class("off", _active_index, _idx), do: ""

  defp segment_class("word", active_index, idx) when active_index == idx,
    do: "bg-primary text-primary-content"

  defp segment_class("word", active_index, idx) when is_integer(active_index) and idx < active_index,
    do: "text-base-content/40"

  defp segment_class("word", _active_index, _idx), do: ""

  defp segment_class("line", active_index, idx) when active_index == idx,
    do: "bg-primary text-primary-content"

  defp segment_class("line", _active_index, _idx), do: ""
end
