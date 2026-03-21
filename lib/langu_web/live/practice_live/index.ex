defmodule LanguWeb.PracticeLive.Index do
  use LanguWeb, :live_view

  alias Langu.Vocabulary

  def mount(_params, _session, socket) do
    user_id = socket.assigns.current_scope.user.id
    lang = socket.assigns.current_scope.learning_language
    due_words = Vocabulary.list_due_words(user_id, lang)
    all_words = Vocabulary.list_saved_words(user_id, lang)

    socket =
      socket
      |> assign(
        all_words: all_words,
        session_done: due_words == [],
        reviewed_count: 0,
        page_title: "Practice"
      )

    socket =
      if connected?(socket) && due_words != [] do
        push_event(socket, "flashcard_deck", %{
          cards: Enum.map(due_words, &card_json/1),
          total: length(due_words)
        })
      else
        socket
      end

    {:ok, socket}
  end

  # JS hook fires this for each rating — just do SM-2 in the background
  def handle_event("card_rated", %{"id" => id, "quality" => quality}, socket) do
    user_id = socket.assigns.current_scope.user.id
    word = Vocabulary.get_saved_word(user_id, id)
    if word, do: Vocabulary.review_word(word, quality)
    {:noreply, socket}
  end

  # JS hook fires when all cards are done
  def handle_event("session_complete", %{"reviewed" => reviewed}, socket) do
    user_id = socket.assigns.current_scope.user.id
    lang = socket.assigns.current_scope.learning_language
    all_words = Vocabulary.list_saved_words(user_id, lang)

    {:noreply,
     assign(socket,
       session_done: true,
       reviewed_count: reviewed,
       all_words: all_words
     )}
  end

  def handle_event("restart", _params, socket) do
    user_id = socket.assigns.current_scope.user.id
    lang = socket.assigns.current_scope.learning_language
    due_words = Vocabulary.list_due_words(user_id, lang)

    socket =
      socket
      |> assign(session_done: due_words == [], reviewed_count: 0)
      |> push_event("flashcard_deck", %{
        cards: Enum.map(due_words, &card_json/1),
        total: length(due_words)
      })

    {:noreply, socket}
  end

  defp card_json(sw) do
    %{
      id: sw.id,
      word: sw.translation.word,
      pronunciation: sw.translation.pronunciation || "",
      translation: sw.translation.translation,
      grammar_notes: sw.translation.grammar_notes || "",
      strength: sw.strength,
      review_count: sw.review_count
    }
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} bg_tasks={@bg_tasks} max_width="max-w-xl">
      <div class="space-y-8">
        <%!-- Header --%>
        <div class="flex items-end justify-between">
          <div>
            <h1 class="font-display text-2xl font-bold tracking-tight">Practice</h1>
            <p id="practice-subtitle" class="text-base-content/40 text-sm mt-0.5">
              <%= if @session_done do %>
                All caught up
              <% else %>
                <span data-fc-remaining>Loading...</span>
              <% end %>
            </p>
          </div>
          <.link :if={@all_words != []} href={~p"/vocabulary/export"} class="btn btn-ghost btn-sm gap-1.5 text-base-content/40">
            <.icon name="hero-arrow-down-tray" class="size-4" /> Anki
          </.link>
        </div>

        <%= if @session_done do %>
          <%!-- Session complete --%>
          <div class="rounded-2xl bg-base-200 border border-base-300 p-10 text-center space-y-5">
            <%= if @reviewed_count > 0 do %>
              <div class="w-14 h-14 rounded-2xl bg-success/10 flex items-center justify-center mx-auto">
                <.icon name="hero-check-circle-solid" class="size-8 text-success" />
              </div>
              <div>
                <p class="font-display text-xl font-bold">Session complete</p>
                <p class="text-base-content/40 mt-1">
                  You reviewed {@reviewed_count} word{if @reviewed_count != 1, do: "s"}. Nice work.
                </p>
              </div>
            <% else %>
              <div class="w-14 h-14 rounded-2xl bg-primary/10 flex items-center justify-center mx-auto">
                <.icon name="hero-clock-solid" class="size-8 text-primary/50" />
              </div>
              <div>
                <p class="font-display text-xl font-bold">Nothing due right now</p>
                <p class="text-base-content/40 mt-1">
                  <%= if @all_words == [] do %>
                    Save words while watching content to build your deck.
                  <% else %>
                    Your words are resting. Come back when they're ready.
                  <% end %>
                </p>
              </div>
            <% end %>

            <div class="flex gap-3 justify-center pt-2">
              <.link navigate={~p"/library"} class="btn btn-primary btn-sm gap-1.5">
                <.icon name="hero-play-solid" class="size-4" /> Browse content
              </.link>
              <button :if={@all_words != []} class="btn btn-ghost btn-sm gap-1.5" phx-click="restart">
                <.icon name="hero-arrow-path" class="size-4" /> Check again
              </button>
            </div>
          </div>

          <%!-- Deck overview --%>
          <%= if @all_words != [] do %>
            <div class="space-y-3">
              <h2 class="font-display text-lg font-semibold">
                Your deck
                <span class="text-base-content/30 font-normal text-sm ml-1">{length(@all_words)}</span>
              </h2>
              <div class="space-y-1.5">
                <div
                  :for={sw <- @all_words}
                  class="flex items-center gap-3 rounded-lg bg-base-200/60 border border-base-300/40 px-4 py-2.5"
                >
                  <div class="flex-1 min-w-0">
                    <span class="font-semibold text-sm">{sw.translation.word}</span>
                    <span class="text-base-content/30 text-sm ml-2">{sw.translation.translation}</span>
                  </div>
                  <div class="flex gap-[3px] shrink-0">
                    <div
                      :for={i <- 1..5}
                      class={[
                        "w-1.5 h-4 rounded-sm",
                        i <= sw.strength && "bg-primary/70",
                        i > sw.strength && "bg-base-300"
                      ]}
                    />
                  </div>
                  <span class="text-[11px] text-base-content/30 tabular-nums w-8 text-right shrink-0">
                    {format_next_review(sw.next_review_at)}
                  </span>
                </div>
              </div>
            </div>
          <% end %>
        <% else %>
          <%!-- JS-managed flashcard — all interactions are instant, server does SM-2 in background --%>
          <div id="flashcard-area" phx-hook="Flashcard" phx-update="ignore">
            <%!-- Progress bar --%>
            <div class="h-1 rounded-full bg-base-300 overflow-hidden mb-8">
              <div data-fc-progress class="h-full bg-primary rounded-full transition-all duration-500 ease-out" style="width: 0%"></div>
            </div>

            <%!-- Card --%>
            <div class="flashcard-scene">
              <div data-fc-inner class="flashcard-inner">
                <%!-- FRONT --%>
                <div data-fc-front class="flashcard-front rounded-2xl bg-base-200 border border-base-300 cursor-pointer">
                  <div class="flex flex-col items-center justify-center text-center h-full px-8 py-12 space-y-4">
                    <div class="space-y-1.5">
                      <p data-fc-word class="font-display text-4xl font-bold tracking-tight"></p>
                      <p data-fc-pron class="text-sm text-base-content/30"></p>
                    </div>
                    <p class="text-xs text-base-content/20 mt-4">Tap to reveal</p>
                  </div>
                </div>

                <%!-- BACK --%>
                <div class="flashcard-back rounded-2xl bg-base-200 border border-base-300 flex flex-col">
                  <div class="flex-1 flex flex-col items-center justify-center text-center px-8 py-8 space-y-4">
                    <p data-fc-word-sm class="text-sm text-base-content/30 font-medium"></p>
                    <div class="space-y-1.5">
                      <p data-fc-trans class="font-display text-3xl font-bold tracking-tight"></p>
                      <p data-fc-pron-back class="text-sm text-base-content/30"></p>
                      <p data-fc-gram class="text-sm text-base-content/40 max-w-xs leading-relaxed mt-2 hidden"></p>
                    </div>
                  </div>

                  <div class="grid grid-cols-4 border-t border-base-300 rounded-b-2xl overflow-hidden">
                    <button data-rate="1" class="py-3.5 text-sm font-medium text-error hover:bg-error/10 focus-visible:bg-error/10 transition-colors cursor-pointer border-r border-base-300 outline-none">Forgot</button>
                    <button data-rate="3" class="py-3.5 text-sm font-medium text-warning hover:bg-warning/10 focus-visible:bg-warning/10 transition-colors cursor-pointer border-r border-base-300 outline-none">Hard</button>
                    <button data-rate="4" class="py-3.5 text-sm font-medium text-success hover:bg-success/10 focus-visible:bg-success/10 transition-colors cursor-pointer border-r border-base-300 outline-none">Good</button>
                    <button data-rate="5" class="py-3.5 text-sm font-medium text-info hover:bg-info/10 focus-visible:bg-info/10 transition-colors cursor-pointer outline-none">Easy</button>
                  </div>
                </div>
              </div>
            </div>

            <%!-- Meta --%>
            <div class="flex items-center justify-center gap-4 text-xs text-base-content/30 mt-6">
              <div class="flex items-center gap-1.5">
                <div class="flex gap-[3px]">
                  <div :for={_ <- 1..5} data-fc-str class="w-1.5 h-3 rounded-sm bg-base-300"></div>
                </div>
                <span>Strength</span>
              </div>
              <span class="text-base-content/15">&middot;</span>
              <span data-fc-review>Review #1</span>
            </div>
          </div>
        <% end %>
      </div>
    </Layouts.app>
    """
  end

  defp format_next_review(nil), do: "Now"

  defp format_next_review(dt) do
    diff = DateTime.diff(dt, DateTime.utc_now(), :second)

    cond do
      diff <= 0 -> "Now"
      diff < 3600 -> "#{div(diff, 60)}m"
      diff < 86_400 -> "#{div(diff, 3600)}h"
      true -> "#{div(diff, 86_400)}d"
    end
  end
end
