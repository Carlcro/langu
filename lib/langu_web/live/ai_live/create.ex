defmodule LanguWeb.AILive.Create do
  use LanguWeb, :live_view

  alias Langu.Content.ContentWorker

  @levels ~w(A1 A2 B1 B2 C1 C2)
  @voices [
    {"Nova (female)", "nova"},
    {"Shimmer (female)", "shimmer"},
    {"Alloy (neutral)", "alloy"},
    {"Echo (male)", "echo"},
    {"Fable (male)", "fable"},
    {"Onyx (male)", "onyx"}
  ]
  @content_types [
    {"Dialogue", "dialogue"},
    {"Interview", "interview"},
    {"Debate", "debate"},
    {"Story", "story"},
    {"News Bulletin", "news"},
    {"Monologue", "monologue"}
  ]

  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Create with AI",
       form:
         to_form(%{
           "topic" => "",
           "level" => "A2",
           "content_type" => "dialogue",
           "language" => "French",
           "lang_code" => "fr",
           "grammar_focus" => "",
           "voice1" => "nova",
           "voice2" => "echo"
         }),
       levels: @levels,
       voices: @voices,
       content_types: @content_types
     )}
  end

  def handle_event("validate", params, socket) do
    {:noreply, assign(socket, form: to_form(params))}
  end

  def handle_event("generate", params, socket) do
    user = socket.assigns.current_scope.user
    _task_id = ContentWorker.generate_ai(user, params)

    {:noreply,
     socket
     |> put_flash(:info, "Content generation started! You can continue browsing.")
     |> push_navigate(to: ~p"/library")}
  end

  defp two_voices?(content_type) do
    content_type in ~w(dialogue interview debate)
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="max-w-2xl mx-auto space-y-6">
        <.header>
          Create with AI
          <:subtitle>
            Generate custom listening practice tailored to your level and interests
          </:subtitle>
        </.header>

        <.form for={@form} phx-submit="generate" phx-change="validate" class="space-y-6">
          <%!-- Content Type --%>
          <div class="form-control">
            <label class="label"><span class="label-text font-medium">Content Type</span></label>
            <div class="grid grid-cols-3 gap-2">
              <label
                :for={{label, value} <- @content_types}
                class={[
                  "btn btn-sm",
                  @form[:content_type].value == value && "btn-primary",
                  @form[:content_type].value != value && "btn-outline"
                ]}
              >
                <input
                  type="radio"
                  name="content_type"
                  value={value}
                  checked={@form[:content_type].value == value}
                  class="hidden"
                    />
                {label}
              </label>
            </div>
          </div>

          <%!-- Topic --%>
          <div class="form-control">
            <label class="label"><span class="label-text font-medium">Topic</span></label>
            <input
              type="text"
              name="topic"
              value={@form[:topic].value}
              placeholder={topic_placeholder(@form[:content_type].value)}
              class="input input-bordered w-full"
              required
            />
            <label class="label">
              <span class="label-text-alt text-base-content/50">
                {topic_hint(@form[:content_type].value)}
              </span>
            </label>
          </div>

          <%!-- Level --%>
          <div class="form-control">
            <label class="label"><span class="label-text font-medium">CEFR Level</span></label>
            <div class="flex gap-2">
              <label
                :for={level <- @levels}
                class={[
                  "btn btn-sm flex-1",
                  @form[:level].value == level && "btn-primary",
                  @form[:level].value != level && "btn-outline"
                ]}
              >
                <input
                  type="radio"
                  name="level"
                  value={level}
                  checked={@form[:level].value == level}
                  class="hidden"
                    />
                {level}
              </label>
            </div>
            <label class="label">
              <span class="label-text-alt text-base-content/50">
                A1 = beginner, C2 = near-native
              </span>
            </label>
          </div>

          <%!-- Language --%>
          <div class="grid grid-cols-2 gap-4">
            <div class="form-control">
              <label class="label"><span class="label-text font-medium">Language</span></label>
              <select name="language" class="select select-bordered">
                <option value="French" selected={@form[:language].value == "French"}>French</option>
                <option value="Spanish" selected={@form[:language].value == "Spanish"}>Spanish</option>
                <option value="German" selected={@form[:language].value == "German"}>German</option>
                <option value="Italian" selected={@form[:language].value == "Italian"}>Italian</option>
                <option value="Portuguese" selected={@form[:language].value == "Portuguese"}>Portuguese</option>
              </select>
            </div>
            <div class="form-control">
              <label class="label"><span class="label-text font-medium">Language code</span></label>
              <select name="lang_code" class="select select-bordered">
                <option value="fr" selected={@form[:lang_code].value == "fr"}>fr</option>
                <option value="es" selected={@form[:lang_code].value == "es"}>es</option>
                <option value="de" selected={@form[:lang_code].value == "de"}>de</option>
                <option value="it" selected={@form[:lang_code].value == "it"}>it</option>
                <option value="pt" selected={@form[:lang_code].value == "pt"}>pt</option>
              </select>
            </div>
          </div>

          <%!-- Grammar Focus (optional) --%>
          <div class="form-control">
            <label class="label"><span class="label-text font-medium">Grammar Focus (optional)</span></label>
            <input
              type="text"
              name="grammar_focus"
              value={@form[:grammar_focus].value}
              placeholder="e.g. passé composé, subjunctive, reflexive verbs..."
              class="input input-bordered w-full"
            />
            <label class="label">
              <span class="label-text-alt text-base-content/50">
                Specific grammar you want to practice — leave blank for general content
              </span>
            </label>
          </div>

          <%!-- Voices --%>
          <%= if two_voices?(@form[:content_type].value) do %>
            <div class="grid grid-cols-2 gap-4">
              <div class="form-control">
                <label class="label"><span class="label-text font-medium">Speaker 1</span></label>
                <select name="voice1" class="select select-bordered">
                  <option
                    :for={{label, value} <- @voices}
                    value={value}
                    selected={@form[:voice1].value == value}
                  >
                    {label}
                  </option>
                </select>
              </div>
              <div class="form-control">
                <label class="label"><span class="label-text font-medium">Speaker 2</span></label>
                <select name="voice2" class="select select-bordered">
                  <option
                    :for={{label, value} <- @voices}
                    value={value}
                    selected={@form[:voice2].value == value}
                  >
                    {label}
                  </option>
                </select>
              </div>
            </div>
          <% else %>
            <div class="form-control">
              <label class="label"><span class="label-text font-medium">Voice</span></label>
              <select name="voice1" class="select select-bordered">
                <option
                  :for={{label, value} <- @voices}
                  value={value}
                  selected={@form[:voice1].value == value}
                >
                  {label}
                </option>
              </select>
            </div>
          <% end %>

          <%!-- Submit --%>
          <button type="submit" class="btn btn-primary w-full">
            <.icon name="hero-sparkles" class="size-5" /> Generate
          </button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  defp topic_placeholder("dialogue"), do: "e.g. ordering coffee, weekend plans..."
  defp topic_placeholder("interview"), do: "e.g. a chef talks about French cuisine..."
  defp topic_placeholder("debate"), do: "e.g. is social media good or bad?..."
  defp topic_placeholder("story"), do: "e.g. a cat's adventure in Paris..."
  defp topic_placeholder("news"), do: "e.g. a new museum opening, a sports event..."
  defp topic_placeholder("monologue"), do: "e.g. how to make crêpes, travel tips for Lyon..."
  defp topic_placeholder(_), do: "e.g. ordering coffee..."

  defp topic_hint("dialogue"), do: "Two people having a natural conversation"
  defp topic_hint("interview"), do: "A host interviews a guest about the topic"
  defp topic_hint("debate"), do: "Two people disagree and present opposing views"
  defp topic_hint("story"), do: "A short narrative read by one voice"
  defp topic_hint("news"), do: "A news anchor reports on the topic"
  defp topic_hint("monologue"), do: "Someone explains or describes something"
  defp topic_hint(_), do: ""
end
