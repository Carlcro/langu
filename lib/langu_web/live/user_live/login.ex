defmodule LanguWeb.UserLive.Login do
  use LanguWeb, :live_view

  alias Langu.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm">
        <div class="text-center mb-8">
          <h1 class="font-display text-3xl font-bold tracking-tight">
            <%= if @current_scope, do: "Reauthenticate", else: "Welcome back" %>
          </h1>
          <p class="text-base-content/40 mt-2 text-sm">
            <%= if @current_scope do %>
              Confirm your identity to continue.
            <% else %>
              Log in to continue learning.
            <% end %>
          </p>
        </div>

        <div :if={local_mail_adapter?()} class="rounded-xl border border-info/20 bg-info/5 p-4 mb-4 text-sm text-base-content/50">
          <p>
            Local mail adapter — visit <.link href="/dev/mailbox" class="underline text-primary">the mailbox</.link> to see sent emails.
          </p>
        </div>

        <%!-- Primary: Magic link (passwordless) --%>
        <div class="rounded-2xl border border-base-300/60 bg-base-100 p-6 shadow-sm">
          <.form
            :let={f}
            for={@form}
            id="login_form_magic"
            action={~p"/users/log-in"}
            phx-submit="submit_magic"
          >
            <.input
              readonly={!!@current_scope}
              field={f[:email]}
              type="email"
              label="Email"
              autocomplete="username"
              spellcheck="false"
              required
              phx-mounted={JS.focus()}
            />
            <.button class="btn btn-primary w-full">
              Continue with email
            </.button>
          </.form>
        </div>

        <%!-- Secondary: Password login (collapsed by default) --%>
        <details class="group mt-4">
          <summary class="flex items-center justify-center gap-2 text-sm text-base-content/30 cursor-pointer hover:text-base-content/50 transition-colors py-2 select-none">
            <span class="h-px flex-1 bg-base-300/40"></span>
            <span class="px-2">or use a password</span>
            <span class="h-px flex-1 bg-base-300/40"></span>
          </summary>

          <div class="rounded-2xl border border-base-300/60 bg-base-100 p-6 shadow-sm mt-3">
            <.form
              :let={f}
              for={@form}
              id="login_form_password"
              action={~p"/users/log-in"}
              phx-submit="submit_password"
              phx-trigger-action={@trigger_submit}
            >
              <.input
                readonly={!!@current_scope}
                field={f[:email]}
                type="email"
                label="Email"
                autocomplete="username"
                spellcheck="false"
                required
              />
              <.input
                field={@form[:password]}
                type="password"
                label="Password"
                autocomplete="current-password"
                spellcheck="false"
              />
              <.button class="btn btn-primary w-full" name={@form[:remember_me].name} value="true">
                Log in and remember me
              </.button>
              <.button class="btn btn-ghost w-full mt-1 text-base-content/40">
                Log in only this time
              </.button>
            </.form>
          </div>
        </details>

        <p :if={!@current_scope} class="text-center text-sm text-base-content/30 mt-5">
          Don't have an account?
          <.link navigate={~p"/users/register"} class="font-medium text-primary hover:text-primary/80 transition-colors">
            Sign up
          </.link>
        </p>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    email =
      Phoenix.Flash.get(socket.assigns.flash, :email) ||
        get_in(socket.assigns, [:current_scope, Access.key(:user), Access.key(:email)])

    form = to_form(%{"email" => email}, as: "user")

    {:ok, assign(socket, form: form, trigger_submit: false)}
  end

  @impl true
  def handle_event("submit_password", _params, socket) do
    {:noreply, assign(socket, :trigger_submit, true)}
  end

  def handle_event("submit_magic", %{"user" => %{"email" => email}}, socket) do
    if user = Accounts.get_user_by_email(email) do
      # Auto-login: generate token and redirect directly
      token = Accounts.create_login_token(user)

      {:noreply,
       socket
       |> redirect(to: ~p"/users/log-in/#{token}")}
    else
      # Don't reveal whether the email exists
      {:noreply,
       socket
       |> put_flash(:info, "If your email is in our system, you will receive instructions shortly.")
       |> push_navigate(to: ~p"/users/log-in")}
    end
  end

  defp local_mail_adapter? do
    Application.get_env(:langu, Langu.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end
