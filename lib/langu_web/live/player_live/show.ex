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

    lines = group_into_lines(segments)

    socket =
      socket
      |> assign(
        source: source,
        transcript: transcript,
        segments: segments,
        lines: lines,
        player_state: "idle",
        speed: 1.0,
        speeds: @speeds,
        highlight_mode: "word",
        view_mode: "split",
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

    # Build compact timestamp list for client-side highlighting
    timestamps =
      Enum.map(segments, fn seg ->
        [seg.start_time, seg.end_time]
      end)

    socket =
      if connected?(socket) do
        socket
        |> push_event("segment_timestamps", %{timestamps: timestamps})
        |> then(fn s -> if video_id, do: push_event(s, "load_video", %{video_id: video_id}), else: s end)
      else
        socket
      end

    {:ok, socket}
  end

  # --- Playback events ---

  def handle_event("time_update", _params, socket) do
    # Highlighting is now handled client-side for zero latency
    {:noreply, socket}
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

  def handle_event("toggle_view_mode", _params, socket) do
    new_mode = if socket.assigns.view_mode == "split", do: "focus", else: "split"
    {:noreply, assign(socket, view_mode: new_mode)}
  end

  def handle_event("toggle_playback", _params, socket) do
    {:noreply, push_event(socket, "toggle_playback", %{})}
  end

  def handle_event("rewind", _params, socket) do
    {:noreply, push_event(socket, "rewind", %{seconds: 5})}
  end

  def handle_event("keydown", %{"key" => "Escape"}, socket) do
    if socket.assigns.view_mode == "focus" do
      {:noreply, assign(socket, view_mode: "split")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("keydown", _params, socket), do: {:noreply, socket}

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
      source_lang = socket.assigns.source.language || socket.assigns.current_scope.learning_language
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

          {:noreply,
           socket
           |> assign(word_saved: true, saved_ids: saved_ids, saved_texts: saved_texts)
           |> push_event("save_state", %{saved: true})}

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

      {:noreply,
       socket
       |> assign(word_saved: false, saved_ids: saved_ids, saved_texts: saved_texts)
       |> push_event("save_state", %{saved: false})}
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
         socket
         |> assign(translation: translation, translating: false, word_saved: word_saved)
         |> push_event("translation_result", %{
           translation: translation.translation,
           pronunciation: translation.pronunciation,
           grammar_notes: translation.grammar_notes || "",
           saved: word_saved
         })}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(translating: false)
         |> push_event("translation_error", %{})}
    end
  end

  # --- Helpers ---

  defp build_context(segments, from, to) do
    start_idx = max(0, from - 5)
    end_idx = min(length(segments) - 1, to + 5)

    segments
    |> Enum.slice(start_idx..end_idx)
    |> Enum.map(& &1.text)
    |> Enum.join(" ")
  end

  defp group_into_lines(segments) do
    {lines, current} =
      segments
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {seg, idx}, {lines, current} ->
        if current == [] do
          {lines, [{seg, idx}]}
        else
          {prev_seg, _prev_idx} = List.last(current)
          gap = seg.start_time - prev_seg.end_time
          long_enough = length(current) >= 5
          ends_punct = String.match?(prev_seg.text, ~r/[.!?;]$/)
          too_long = length(current) >= 14

          if too_long or gap > 0.6 or (ends_punct and long_enough) do
            {lines ++ [current], [{seg, idx}]}
          else
            {lines, current ++ [{seg, idx}]}
          end
        end
      end)

    if current != [], do: lines ++ [current], else: lines
  end

  defp in_selected_range?(nil, _idx), do: false
  defp in_selected_range?({from, to}, idx), do: idx >= from and idx <= to

  defp format_duration(nil), do: nil

  defp format_duration(seconds) when is_integer(seconds) do
    minutes = div(seconds, 60)
    secs = rem(seconds, 60)
    "#{minutes}:#{String.pad_leading(Integer.to_string(secs), 2, "0")}"
  end

  defp format_duration(_), do: nil

  # --- Render ---

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} bg_tasks={@bg_tasks} max_width="max-w-7xl">
      <div
        id="player-page"
        data-view-mode={@view_mode}
        phx-window-keydown="keydown"
        class={[
          @view_mode == "focus" && "fixed inset-0 z-50 bg-base-100 flex flex-col"
        ]}
      >
        <%!-- HEADER BAR --%>
        <div class={[
          "flex items-center gap-3",
          @view_mode == "split" && "mb-4",
          @view_mode == "focus" && "px-6 py-3 shrink-0 border-b border-base-300/50 bg-base-200/50"
        ]}>
          <%!-- Back button (split only) --%>
          <.link
            :if={@view_mode == "split"}
            navigate={~p"/library"}
            class="btn btn-ghost btn-sm btn-circle shrink-0"
          >
            <.icon name="hero-arrow-left" class="size-4" />
          </.link>

          <%!-- Title + meta --%>
          <div class="min-w-0 flex-1">
            <h1 class={[
              "font-display font-bold truncate",
              @view_mode == "split" && "text-xl",
              @view_mode == "focus" && "text-sm text-base-content/50"
            ]}>
              {@source.title || "Untitled"}
            </h1>
            <div :if={@view_mode == "split"} class="flex items-center gap-2 mt-0.5">
              <span class="text-[11px] uppercase tracking-wider font-semibold bg-base-300 px-2 py-0.5 rounded text-base-content/40">
                {@source.language || "?"}
              </span>
              <span :if={@source.level} class="text-[11px] uppercase tracking-wider font-semibold bg-primary/10 text-primary px-2 py-0.5 rounded">
                {@source.level}
              </span>
              <span :if={format_duration(@source.duration)} class="text-xs text-base-content/30 tabular-nums">
                {format_duration(@source.duration)}
              </span>
            </div>
          </div>

          <%!-- Controls --%>
          <div class="flex items-center gap-2 shrink-0">
            <div class="hidden sm:flex items-center gap-1.5">
              <div class="join">
                <button
                  :for={s <- @speeds}
                  class={["join-item btn btn-xs", @speed == s && "btn-primary" || "btn-ghost"]}
                  phx-click="set_speed"
                  phx-value-speed={Float.to_string(s)}
                >
                  {s}x
                </button>
              </div>
            </div>
            <div class="hidden sm:flex items-center gap-1.5">
              <div class="join">
                <button
                  :for={mode <- ~w(word line off)}
                  class={["join-item btn btn-xs", @highlight_mode == mode && "btn-primary" || "btn-ghost"]}
                  phx-click="set_highlight_mode"
                  phx-value-mode={mode}
                >
                  {String.capitalize(mode)}
                </button>
              </div>
            </div>
            <button class="btn btn-sm btn-ghost gap-1.5" phx-click="toggle_view_mode">
              <%= if @view_mode == "split" do %>
                <.icon name="hero-arrows-pointing-out" class="size-4" />
                <span class="hidden sm:inline text-xs">Focus</span>
              <% else %>
                <.icon name="hero-x-mark" class="size-4" />
                <span class="hidden sm:inline text-xs">Exit</span>
              <% end %>
            </button>
          </div>
        </div>

        <%!-- CONTENT AREA --%>
        <div class={[
          @view_mode == "split" && @source.type == "youtube" && "flex flex-col lg:flex-row gap-5",
          @view_mode == "split" && @source.type != "youtube" && "space-y-4",
          @view_mode == "focus" && "flex-1 flex flex-col overflow-hidden relative"
        ]}>
          <%!-- MEDIA PLAYER --%>
          <div id="media-wrapper" class={[
            @view_mode == "split" && @source.type == "youtube" && "lg:w-[42%] xl:w-[38%] shrink-0",
            @view_mode == "split" && @source.type != "youtube" && "",
            @view_mode == "focus" && @source.type == "youtube" && "absolute top-4 right-4 w-56 lg:w-72 z-10 rounded-xl shadow-2xl overflow-hidden opacity-70 hover:opacity-100 transition-opacity duration-300",
            @view_mode == "focus" && @source.type != "youtube" && "absolute bottom-4 left-1/2 -translate-x-1/2 z-10 w-96 max-w-[90vw]"
          ]}>
            <div class={[@view_mode == "split" && @source.type == "youtube" && "lg:sticky lg:top-24 space-y-3"]}>
              <%= if @source.type == "youtube" do %>
                <div id="player-hook" phx-hook="Player" phx-update="ignore" class="aspect-video bg-base-300 rounded-xl overflow-hidden shadow-lg">
                  <div id="yt-player"></div>
                </div>
              <% else %>
                <div id="audio-player-hook" phx-hook="AudioPlayer" phx-update="ignore" class={[
                  "rounded-xl overflow-hidden",
                  @view_mode == "split" && "bg-base-200 border border-base-300 p-4",
                  @view_mode == "focus" && "bg-base-200/90 backdrop-blur-sm p-3"
                ]}>
                  <audio controls class="w-full" src={@source.audio_url}></audio>
                </div>
              <% end %>

              <%!-- Mobile controls (below video, visible only on small screens) --%>
              <div :if={@view_mode == "split"} class="flex flex-wrap items-center gap-2 sm:hidden">
                <div class="join">
                  <button
                    :for={s <- @speeds}
                    class={["join-item btn btn-xs", @speed == s && "btn-primary" || "btn-ghost"]}
                    phx-click="set_speed"
                    phx-value-speed={Float.to_string(s)}
                  >
                    {s}x
                  </button>
                </div>
                <div class="join">
                  <button
                    :for={mode <- ~w(word line off)}
                    class={["join-item btn btn-xs", @highlight_mode == mode && "btn-primary" || "btn-ghost"]}
                    phx-click="set_highlight_mode"
                    phx-value-mode={mode}
                  >
                    {String.capitalize(mode)}
                  </button>
                </div>
              </div>
            </div>
          </div>

          <%!-- TRANSCRIPT --%>
          <div class={[
            "flex-1 min-w-0 relative",
            @view_mode == "focus" && "flex flex-col overflow-hidden"
          ]}>
            <div
              id="transcript"
              phx-hook="WordSelect"
              class={[
                "select-none",
                @view_mode == "split" && "rounded-xl bg-base-200/50 border border-base-300/40 p-5 sm:p-7 overflow-y-auto player-transcript-scroll",
                @view_mode == "focus" && "flex-1 overflow-y-auto scroll-smooth"
              ]}
            >
              <%= if @segments == [] do %>
                <div class="flex flex-col items-center justify-center py-16 gap-3 text-base-content/40">
                  <%= if @transcript && @transcript.status in ~w(pending processing) do %>
                    <span class="loading loading-spinner loading-lg"></span>
                    <p class="text-sm">Transcript is being processed...</p>
                  <% else %>
                    <.icon name="hero-document-text" class="size-10 opacity-30" />
                    <p class="text-sm">No transcript available yet.</p>
                  <% end %>
                </div>
              <% else %>
                <div class={[
                  @view_mode == "focus" && "max-w-3xl mx-auto px-6 sm:px-12 py-[40vh]"
                ]}>
                  <div
                    :for={{line, line_idx} <- Enum.with_index(@lines)}
                    class={[
                      "transcript-line flex flex-wrap",
                      @view_mode == "split" && "gap-x-1.5 gap-y-1 mb-3 leading-relaxed",
                      @view_mode == "focus" && "gap-x-2.5 gap-y-1.5 mb-8 justify-center leading-loose"
                    ]}
                    data-line-idx={line_idx}
                  >
                    <span
                      :for={{seg, idx} <- line}
                      id={"seg-#{idx}"}
                      data-word-index={idx}
                      data-seg-idx={idx}
                      data-active="false"
                      class={[
                        "cursor-pointer rounded transition-all duration-150",
                        @view_mode == "split" && "px-1 py-0.5 text-base hover:bg-primary/15",
                        @view_mode == "focus" && "px-1.5 py-1 text-2xl sm:text-3xl lg:text-4xl hover:bg-primary/10",
                        in_selected_range?(@selected_range, idx) && "bg-secondary/30",
                        MapSet.member?(@saved_texts, String.downcase(seg.text)) && "underline decoration-primary decoration-2 underline-offset-4"
                      ]}
                    >
                      {seg.text}
                    </span>
                  </div>
                </div>
              <% end %>
            </div>

          </div>

          <%!-- Mobile playback controls (small screens) --%>
          <div
            class={[
              "sm:hidden flex items-center gap-1 bg-base-200/90 backdrop-blur-sm rounded-full shadow-lg border border-base-300/50 p-1",
              @view_mode == "focus" && "fixed bottom-6 left-1/2 -translate-x-1/2 z-20",
              @view_mode == "split" && "fixed bottom-4 right-4 z-20"
            ]}
          >
            <button
              phx-click="rewind"
              class="btn btn-ghost btn-sm rounded-full px-2 gap-0.5"
              aria-label="Rewind 5 seconds"
            >
              <.icon name="hero-backward" class="size-4" />
              <span class="text-[11px] font-semibold tabular-nums">5</span>
            </button>
            <button
              phx-click="toggle_playback"
              class="btn btn-primary btn-circle btn-md"
              aria-label={if @player_state == "playing", do: "Pause", else: "Play"}
            >
              <%= if @player_state == "playing" do %>
                <.icon name="hero-pause-solid" class="size-6" />
              <% else %>
                <.icon name="hero-play-solid" class="size-6" />
              <% end %>
            </button>
            <button
              phx-click="rewind"
              class="btn btn-ghost btn-circle btn-sm invisible"
              aria-hidden="true"
            >
              <.icon name="hero-backward" class="size-5" />
            </button>
          </div>
        </div>
      </div>

      <%!-- Translation tooltip is created and managed by the WordSelect JS hook for instant response --%>
    </Layouts.app>
    """
  end
end
