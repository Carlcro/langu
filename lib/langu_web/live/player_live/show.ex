defmodule LanguWeb.PlayerLive.Show do
  use LanguWeb, :live_view

  alias Langu.Content
  alias Langu.Content.YouTube
  alias Langu.Vocabulary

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
    user_id = socket.assigns.current_scope.user.id
    saved_ids = Vocabulary.saved_word_ids(user_id)
    saved_texts = Vocabulary.saved_word_texts(user_id)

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
        video_id: video_id,
        selected_word: nil,
        selected_range: nil,
        translation: nil,
        translating: false,
        word_saved: false,
        saved_ids: saved_ids,
        saved_texts: saved_texts
      )

    socket =
      if connected?(socket) && video_id do
        push_event(socket, "load_video", %{video_id: video_id})
      else
        socket
      end

    {:ok, socket}
  end

  # --- Playback events ---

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

  # --- Word translation events ---

  def handle_event("select_words", %{"from" => from, "to" => to}, socket) do
    segments = socket.assigns.segments
    from_seg = Enum.at(segments, from)

    if from_seg do
      # Build the selected phrase from the range
      selected_text =
        segments
        |> Enum.slice(from..to)
        |> Enum.map(& &1.text)
        |> Enum.join(" ")

      socket =
        assign(socket,
          selected_word: selected_text,
          selected_range: {from, to},
          translation: nil,
          translating: true,
          word_saved: false
        )

      context = build_context(segments, from, to)
      source_lang = socket.assigns.source.language || "fr"
      send(self(), {:translate, selected_text, source_lang, "en", context})

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_event("close_tooltip", _params, socket) do
    {:noreply, assign(socket, selected_word: nil, selected_range: nil, translation: nil)}
  end

  def handle_event("save_word", _params, socket) do
    user = socket.assigns.current_scope.user
    translation = socket.assigns.translation
    source = socket.assigns.source

    if translation do
      case Vocabulary.save_word(user, translation, source) do
        {:ok, _saved} ->
          saved_ids = MapSet.put(socket.assigns.saved_ids, translation.id)
          saved_texts = MapSet.put(socket.assigns.saved_texts, String.downcase(translation.word))
          {:noreply, assign(socket, word_saved: true, saved_ids: saved_ids, saved_texts: saved_texts)}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to save word")}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("unsave_word", _params, socket) do
    user_id = socket.assigns.current_scope.user.id
    translation = socket.assigns.translation

    if translation do
      Vocabulary.unsave_word(user_id, translation.id)
      saved_ids = MapSet.delete(socket.assigns.saved_ids, translation.id)
      saved_texts = MapSet.delete(socket.assigns.saved_texts, String.downcase(translation.word))
      {:noreply, assign(socket, word_saved: false, saved_ids: saved_ids, saved_texts: saved_texts)}
    else
      {:noreply, socket}
    end
  end

  # --- Translation handler ---

  def handle_info({:translate, word, source_lang, target_lang, context}, socket) do
    case Vocabulary.translate_word(word, source_lang, target_lang, context) do
      {:ok, translation} ->
        user_id = socket.assigns.current_scope.user.id
        word_saved = Vocabulary.word_saved?(user_id, translation.id)

        {:noreply,
         assign(socket,
           translation: translation,
           translating: false,
           word_saved: word_saved
         )}

      {:error, _reason} ->
        {:noreply, assign(socket, translating: false)}
    end
  end

  # --- Helpers ---

  defp find_active_segment([], _time), do: nil

  defp find_active_segment(segments, time) do
    Enum.find_index(segments, fn seg ->
      time >= seg.start_time && time < seg.end_time
    end)
  end

  defp build_context(segments, from, to) do
    start_idx = max(0, from - 5)
    end_idx = min(length(segments) - 1, to + 5)

    segments
    |> Enum.slice(start_idx..end_idx)
    |> Enum.map(& &1.text)
    |> Enum.join(" ")
  end

  # --- Render ---

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="space-y-6">
        <%!-- Player --%>
        <%= if @source.type == "youtube" do %>
          <div id="player-hook" phx-hook="Player" phx-update="ignore" class="aspect-video bg-base-300 rounded-lg overflow-hidden">
            <div id="yt-player"></div>
          </div>
        <% else %>
          <div id="audio-player-hook" phx-hook="AudioPlayer" phx-update="ignore" class="bg-base-300 rounded-lg p-6">
            <audio controls class="w-full" src={@source.audio_url}></audio>
          </div>
        <% end %>

        <%!-- Controls --%>
        <div class="flex items-center gap-4 flex-wrap">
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
        <div id="transcript" phx-hook="WordSelect" class="card bg-base-200 p-6 max-h-96 overflow-y-auto relative select-none">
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
                data-word-index={idx}
                class={[
                  "cursor-pointer px-0.5 rounded transition-colors hover:bg-primary/20",
                  segment_class(@highlight_mode, @active_index, idx),
                  in_selected_range?(@selected_range, idx) && "bg-secondary/30",
                  MapSet.member?(@saved_texts, String.downcase(seg.text)) && "underline decoration-primary decoration-2"
                ]}
                data-active={@active_index == idx}
              >
                {seg.text}
              </span>
            </div>
          <% end %>
        </div>

        <%!-- Translation Tooltip --%>
        <%= if @selected_word do %>
          <div class="card bg-base-100 shadow-xl border border-base-300 p-4 space-y-3">
            <div class="flex justify-between items-start">
              <div>
                <h3 class="text-lg font-bold">{@selected_word}</h3>
                <%= if @translation do %>
                  <p class="text-sm text-base-content/60">{@translation.pronunciation}</p>
                <% end %>
              </div>
              <button class="btn btn-ghost btn-sm btn-circle" phx-click="close_tooltip">
                <.icon name="hero-x-mark" class="size-4" />
              </button>
            </div>

            <%= if @translating do %>
              <div class="flex items-center gap-2 text-base-content/50">
                <span class="loading loading-dots loading-sm"></span>
                Translating...
              </div>
            <% end %>

            <%= if @translation do %>
              <div class="space-y-2">
                <p class="text-xl">{@translation.translation}</p>
                <%= if @translation.grammar_notes && @translation.grammar_notes != "" do %>
                  <p class="text-sm text-base-content/60">{@translation.grammar_notes}</p>
                <% end %>
              </div>

              <div class="flex gap-2">
                <%= if @word_saved do %>
                  <button class="btn btn-sm btn-outline btn-error" phx-click="unsave_word">
                    <.icon name="hero-bookmark-solid" class="size-4" /> Saved
                  </button>
                <% else %>
                  <button class="btn btn-sm btn-primary" phx-click="save_word">
                    <.icon name="hero-bookmark" class="size-4" /> Save to Deck
                  </button>
                <% end %>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </Layouts.app>
    """
  end

  # --- CSS class helpers ---

  defp segment_class("off", _active_index, _idx), do: ""

  defp segment_class("word", active_index, idx) when active_index == idx,
    do: "bg-primary text-primary-content"

  defp segment_class("word", active_index, idx) when is_integer(active_index) and idx < active_index,
    do: "text-base-content/40"

  defp segment_class("word", _active_index, _idx), do: ""

  defp segment_class("line", active_index, idx) when active_index == idx,
    do: "bg-primary text-primary-content"

  defp segment_class("line", _active_index, _idx), do: ""

  defp in_selected_range?(nil, _idx), do: false
  defp in_selected_range?({from, to}, idx), do: idx >= from and idx <= to

end
