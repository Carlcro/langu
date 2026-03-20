defmodule LanguWeb.UserLive.Registration do
  use LanguWeb, :live_view

  alias Langu.Accounts
  alias Langu.Accounts.User

  @languages [
    {"fr", "French", "🇫🇷"},
    {"es", "Spanish", "🇪🇸"},
    {"de", "German", "🇩🇪"},
    {"en", "English", "🇬🇧"}
  ]

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm">
        <div class="text-center mb-8">
          <h1 class="font-display text-3xl font-bold tracking-tight">Create your account</h1>
          <p class="text-base-content/40 mt-2 text-sm">
            Start learning through immersion.
          </p>
        </div>

        <div class="rounded-2xl border border-base-300/60 bg-base-100 p-6 shadow-sm">
          <.form for={@form} id="registration_form" phx-submit="save" phx-change="validate">
            <div class="mb-4">
              <label class="block text-sm font-medium mb-2">I want to learn</label>
              <div class="grid grid-cols-2 gap-2">
                <label
                  :for={{code, name, flag} <- @languages}
                  class="radio-pill radio-pill-primary"
                >
                  <input
                    type="radio"
                    name={@form[:learning_language].name}
                    value={code}
                    checked={to_string(@form[:learning_language].value) == code}
                    class="hidden"
                  />
                  <span class="flex items-center gap-2 text-sm font-medium">
                    <span class="text-base">{flag}</span> {name}
                  </span>
                </label>
              </div>
            </div>

            <.input
              field={@form[:email]}
              type="email"
              label="Email"
              autocomplete="username"
              spellcheck="false"
              required
              phx-mounted={JS.focus()}
            />

            <.button phx-disable-with="Creating account..." class="btn btn-primary w-full">
              Get started
            </.button>
          </.form>
        </div>

        <p class="text-center text-sm text-base-content/30 mt-5">
          Already have an account?
          <.link navigate={~p"/users/log-in"} class="font-medium text-primary hover:text-primary/80 transition-colors">
            Log in
          </.link>
        </p>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: LanguWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    changeset = User.registration_changeset(%User{}, %{}, validate_unique: false)

    {:ok,
     socket
     |> assign(:languages, @languages)
     |> assign_form(changeset),
     temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("save", %{"user" => user_params}, socket) do
    case Accounts.register_user(user_params) do
      {:ok, user} ->
        token = Accounts.create_login_token(user)

        {:noreply,
         socket
         |> put_flash(:info, "Account created successfully!")
         |> redirect(to: ~p"/users/log-in/#{token}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = User.registration_changeset(%User{}, user_params, validate_unique: false)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end
end
