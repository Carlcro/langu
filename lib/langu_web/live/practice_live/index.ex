defmodule LanguWeb.PracticeLive.Index do
  use LanguWeb, :live_view

  alias Langu.Vocabulary

  def mount(_params, _session, socket) do
    user_id = socket.assigns.current_scope.user.id
    due_words = Vocabulary.list_due_words(user_id)
    all_words = Vocabulary.list_saved_words(user_id)

    {:ok,
     assign(socket,
       due_words: due_words,
       all_words: all_words,
       current_card: List.first(due_words),
       remaining: length(due_words),
       revealed: false,
       session_done: due_words == [],
       reviewed_count: 0,
       page_title: "Practice"
     )}
  end

  def handle_event("reveal", _params, socket) do
    {:noreply, assign(socket, revealed: true)}
  end

  def handle_event("rate", %{"quality" => quality_str}, socket) do
    quality = String.to_integer(quality_str)
    card = socket.assigns.current_card

    {:ok, _updated} = Vocabulary.review_word(card, quality)

    # Move to next card
    remaining = socket.assigns.due_words |> tl()
    next_card = List.first(remaining)
    reviewed = socket.assigns.reviewed_count + 1

    {:noreply,
     assign(socket,
       due_words: remaining,
       current_card: next_card,
       remaining: length(remaining),
       revealed: false,
       session_done: remaining == [],
       reviewed_count: reviewed
     )}
  end

  def handle_event("restart", _params, socket) do
    user_id = socket.assigns.current_scope.user.id
    due_words = Vocabulary.list_due_words(user_id)

    {:noreply,
     assign(socket,
       due_words: due_words,
       current_card: List.first(due_words),
       remaining: length(due_words),
       revealed: false,
       session_done: due_words == [],
       reviewed_count: 0
     )}
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="space-y-6 max-w-lg mx-auto">
        <.header>
          Practice
          <:actions>
            <%= if @all_words != [] do %>
              <.link href={~p"/vocabulary/export"} class="btn btn-sm btn-outline gap-1.5">
                <.icon name="hero-arrow-down-tray" class="size-4" /> Export for Anki
              </.link>
            <% end %>
          </:actions>
          <:subtitle>
            <%= if @session_done do %>
              All caught up!
            <% else %>
              {@ remaining} card{if @remaining != 1, do: "s"} remaining
            <% end %>
          </:subtitle>
        </.header>

        <%= if @session_done do %>
          <%!-- Session complete --%>
          <div class="card bg-base-200 p-8 text-center space-y-4">
            <%= if @reviewed_count > 0 do %>
              <p class="text-4xl">&#127881;</p>
              <p class="text-lg font-semibold">Session complete!</p>
              <p class="text-base-content/60">You reviewed {@reviewed_count} card{if @reviewed_count != 1, do: "s"}.</p>
            <% else %>
              <p class="text-lg font-semibold">No cards due for review</p>
              <p class="text-base-content/60">
                <%= if @all_words == [] do %>
                  Save words from the player to build your deck.
                <% else %>
                  Come back later when words are due.
                <% end %>
              </p>
            <% end %>

            <div class="flex gap-2 justify-center">
              <.link navigate={~p"/library"} class="btn btn-primary">
                <.icon name="hero-play" class="size-5" /> Go to Library
              </.link>
              <%= if @all_words != [] do %>
                <button class="btn btn-outline" phx-click="restart">
                  <.icon name="hero-arrow-path" class="size-5" /> Check Again
                </button>
              <% end %>
            </div>
          </div>

          <%!-- Word list --%>
          <%= if @all_words != [] do %>
            <div class="space-y-2">
              <h2 class="text-lg font-semibold">Your Deck ({length(@all_words)} words)</h2>
              <div class="overflow-x-auto">
                <table class="table table-sm">
                  <thead>
                    <tr>
                      <th>Word</th>
                      <th>Translation</th>
                      <th>Strength</th>
                      <th>Next Review</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr :for={sw <- @all_words}>
                      <td class="font-medium">{sw.translation.word}</td>
                      <td>{sw.translation.translation}</td>
                      <td>
                        <div class="flex gap-0.5">
                          <div
                            :for={i <- 1..5}
                            class={[
                              "w-2 h-2 rounded-full",
                              i <= sw.strength && "bg-primary",
                              i > sw.strength && "bg-base-300"
                            ]}
                          />
                        </div>
                      </td>
                      <td class="text-xs text-base-content/50">
                        {format_next_review(sw.next_review_at)}
                      </td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </div>
          <% end %>
        <% else %>
          <%!-- Flashcard --%>
          <div class="card bg-base-200 p-8 min-h-64 flex flex-col items-center justify-center space-y-6">
            <%!-- Front: source word --%>
            <div class="text-center space-y-2">
              <p class="text-3xl font-bold">{@current_card.translation.word}</p>
              <p class="text-sm text-base-content/50">{@current_card.translation.pronunciation}</p>
            </div>

            <%= if @revealed do %>
              <%!-- Back: translation + notes --%>
              <div class="divider"></div>
              <div class="text-center space-y-2">
                <p class="text-2xl">{@current_card.translation.translation}</p>
                <%= if @current_card.translation.grammar_notes != "" do %>
                  <p class="text-sm text-base-content/60">{@current_card.translation.grammar_notes}</p>
                <% end %>
              </div>

              <%!-- Rating buttons --%>
              <div class="flex gap-2 flex-wrap justify-center pt-4">
                <button class="btn btn-sm btn-error" phx-click="rate" phx-value-quality="1">
                  Forgot
                </button>
                <button class="btn btn-sm btn-warning" phx-click="rate" phx-value-quality="3">
                  Hard
                </button>
                <button class="btn btn-sm btn-success" phx-click="rate" phx-value-quality="4">
                  Good
                </button>
                <button class="btn btn-sm btn-info" phx-click="rate" phx-value-quality="5">
                  Easy
                </button>
              </div>
            <% else %>
              <%!-- Reveal button --%>
              <button class="btn btn-primary btn-wide" phx-click="reveal">
                Show Answer
              </button>
            <% end %>
          </div>

          <%!-- Strength indicator --%>
          <div class="flex items-center gap-2 justify-center text-sm text-base-content/60">
            <span>Strength:</span>
            <div class="flex gap-0.5">
              <div
                :for={i <- 1..5}
                class={[
                  "w-3 h-3 rounded-full",
                  i <= @current_card.strength && "bg-primary",
                  i > @current_card.strength && "bg-base-300"
                ]}
              />
            </div>
            <span>Review #{@current_card.review_count + 1}</span>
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
