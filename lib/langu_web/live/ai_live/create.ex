defmodule LanguWeb.AILive.Create do
  use LanguWeb, :live_view

  alias Langu.Content.ContentWorker

  @levels ~w(A1 A2 B1 B2 C1 C2)
  @content_types [
    {"Dialogue", "dialogue", "hero-chat-bubble-left-right-solid", "Two people talking"},
    {"Interview", "interview", "hero-microphone-solid", "Host meets guest"},
    {"Debate", "debate", "hero-scale-solid", "Opposing views"},
    {"Story", "story", "hero-book-open-solid", "A short narrative"},
    {"News", "news", "hero-newspaper-solid", "Breaking story"},
    {"Monologue", "monologue", "hero-user-solid", "One voice explains"}
  ]
  @languages [
    {"French", "fr"},
    {"Spanish", "es"},
    {"German", "de"},
    {"Italian", "it"},
    {"Portuguese", "pt"}
  ]

  @code_to_name %{"fr" => "French", "es" => "Spanish", "de" => "German", "en" => "English", "it" => "Italian", "pt" => "Portuguese"}

  def mount(_params, _session, socket) do
    lang_code = socket.assigns.current_scope.learning_language
    lang_name = @code_to_name[lang_code] || "French"

    {:ok,
     assign(socket,
       page_title: "Create with AI",
       form:
         to_form(%{
           "topic" => "",
           "level" => "A2",
           "content_type" => "dialogue",
           "language" => lang_name,
           "lang_code" => lang_code,
           "grammar_focus" => "",
         }),
       levels: @levels,
       content_types: @content_types,
       languages: @languages
     )}
  end

  def handle_event("validate", params, socket) do
    # Auto-sync lang_code from language selection
    lang_codes = %{"French" => "fr", "Spanish" => "es", "German" => "de", "Italian" => "it", "Portuguese" => "pt"}
    params = Map.put(params, "lang_code", Map.get(lang_codes, params["language"], "fr"))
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

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} max_width="max-w-2xl">
      <div class="space-y-8">
        <%!-- Header --%>
        <div>
          <h1 class="font-display text-2xl font-bold tracking-tight">Create with AI</h1>
          <p class="text-base-content/40 text-sm mt-1">
            Generate listening practice on any topic, at your exact level
          </p>
        </div>

        <.form for={@form} phx-submit="generate" phx-change="validate" class="space-y-8">
          <%!-- Content Type — visual cards --%>
          <div class="space-y-2.5">
            <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">What kind of content?</label>
            <div class="grid grid-cols-3 sm:grid-cols-6 gap-2">
              <label
                :for={{label, value, icon, _desc} <- @content_types}
                class="radio-pill radio-pill-primary relative flex flex-col items-center gap-1.5 rounded-xl border border-base-300 p-3 cursor-pointer text-base-content/50 hover:border-primary/30 hover:text-base-content/70"
              >
                <input type="radio" name="content_type" value={value} checked={@form[:content_type].value == value} class="hidden" />
                <.icon name={icon} class="size-5" />
                <span class="text-xs font-medium text-center leading-tight">{label}</span>
              </label>
            </div>
            <div class="text-xs text-base-content/30">
              <span :for={{_l, value, _i, _d} <- @content_types} data-hint-type={value} class="hidden">{topic_hint(value)}</span>
            </div>
          </div>

          <%!-- Topic --%>
          <div class="space-y-2">
            <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Topic</label>
            <input
              type="text"
              name="topic"
              value={@form[:topic].value}
              placeholder={topic_placeholder(@form[:content_type].value)}
              class="input input-bordered w-full focus:border-primary"
              required
            />
          </div>

          <%!-- Level + Language row --%>
          <div class="grid sm:grid-cols-2 gap-6">
            <%!-- Level --%>
            <div class="space-y-2.5">
              <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Level</label>
              <div class="flex gap-1.5">
                <label
                  :for={level <- @levels}
                  class={[
                    "radio-pill flex-1 text-center py-2 rounded-lg text-sm font-medium cursor-pointer border border-base-300 text-base-content/40 hover:border-base-content/20",
                    level_pill_class(level)
                  ]}
                >
                  <input type="radio" name="level" value={level} checked={@form[:level].value == level} class="hidden" />
                  {level}
                </label>
              </div>
              <div class="text-xs text-base-content/30">
                <span :for={level <- @levels} data-hint-level={level} class="hidden">{level_description(level)}</span>
              </div>
            </div>

            <%!-- Language --%>
            <div class="space-y-2.5">
              <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Language</label>
              <div class="flex gap-1.5">
                <label
                  :for={{lang, code} <- @languages}
                  class="radio-pill radio-pill-primary flex-1 text-center py-2 rounded-lg text-sm font-medium cursor-pointer border border-base-300 text-base-content/40 hover:border-base-content/20"
                >
                  <input type="radio" name="language" value={lang} checked={@form[:language].value == lang} class="hidden" />
                  {code}
                </label>
              </div>
              <input type="hidden" name="lang_code" value={@form[:lang_code].value} />
            </div>
          </div>


          <%!-- Grammar Focus --%>
          <div class="space-y-2">
            <label class="text-xs text-base-content/40 font-medium uppercase tracking-wider">Grammar focus <span class="normal-case text-base-content/20">(optional)</span></label>
            <input
              type="text"
              name="grammar_focus"
              value={@form[:grammar_focus].value}
              placeholder="e.g. passé composé, subjunctive, reflexive verbs..."
              class="input input-bordered w-full focus:border-primary"
            />
            <p class="text-xs text-base-content/20">The AI will naturally incorporate this grammar into the content</p>
          </div>

          <%!-- Generate --%>
          <button type="submit" class="btn btn-primary w-full gap-2 shadow-sm shadow-primary/15">
            <.icon name="hero-sparkles-solid" class="size-5" />
            Generate content
          </button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  defp level_pill_class(level) when level in ~w(A1 A2), do: "radio-pill-success"
  defp level_pill_class(level) when level in ~w(B1 B2), do: "radio-pill-warning"
  defp level_pill_class(_), do: "radio-pill-error"

  defp level_description("A1"), do: "Simple words and phrases, present tense"
  defp level_description("A2"), do: "Basic conversations, simple past and future"
  defp level_description("B1"), do: "Everyday topics, varied tenses"
  defp level_description("B2"), do: "Complex ideas, idiomatic expressions"
  defp level_description("C1"), do: "Nuanced expression, advanced grammar"
  defp level_description("C2"), do: "Near-native fluency, all registers"
  defp level_description(_), do: ""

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
