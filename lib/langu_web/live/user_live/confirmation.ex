defmodule LanguWeb.UserLive.Confirmation do
  use LanguWeb, :live_view

  alias Langu.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm">
        <div class="text-center mb-8">
          <div class="inline-flex items-center justify-center size-14 rounded-full bg-primary/10 mb-4">
            <.icon name="hero-check" class="size-7 text-primary" />
          </div>
          <h1 class="font-display text-3xl font-bold tracking-tight">Welcome!</h1>
          <p class="text-base-content/40 mt-2 text-sm">{@user.email}</p>
        </div>

        <div class="rounded-2xl border border-base-300/60 bg-base-100 p-6 shadow-sm">
          <.form
            :if={!@user.confirmed_at}
            for={@form}
            id="confirmation_form"
            phx-mounted={JS.focus_first()}
            phx-submit="submit"
            action={~p"/users/log-in?_action=confirmed"}
            phx-trigger-action={@trigger_submit}
          >
            <input type="hidden" name={@form[:token].name} value={@form[:token].value} />
            <.button
              name={@form[:remember_me].name}
              value="true"
              phx-disable-with="Confirming..."
              class="btn btn-primary w-full"
            >
              Confirm and stay logged in
            </.button>
            <.button phx-disable-with="Confirming..." class="btn btn-ghost w-full mt-1 text-base-content/40">
              Log in only this time
            </.button>
          </.form>

          <.form
            :if={@user.confirmed_at}
            for={@form}
            id="login_form"
            phx-submit="submit"
            phx-mounted={JS.focus_first()}
            action={~p"/users/log-in"}
            phx-trigger-action={@trigger_submit}
          >
            <input type="hidden" name={@form[:token].name} value={@form[:token].value} />
            <%= if @current_scope do %>
              <.button phx-disable-with="Logging in..." class="btn btn-primary w-full">
                Continue
              </.button>
            <% else %>
              <.button
                name={@form[:remember_me].name}
                value="true"
                phx-disable-with="Logging in..."
                class="btn btn-primary w-full"
              >
                Stay logged in
              </.button>
              <.button phx-disable-with="Logging in..." class="btn btn-ghost w-full mt-1 text-base-content/40">
                Log in only this time
              </.button>
            <% end %>
          </.form>
        </div>

        <p :if={!@user.confirmed_at} class="text-center text-sm text-base-content/25 mt-5">
          Prefer passwords? You can set one in
          <.link navigate={~p"/users/settings"} class="text-primary hover:text-primary/80 transition-colors">settings</.link>.
        </p>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    if user = Accounts.get_user_by_magic_link_token(token) do
      form = to_form(%{"token" => token}, as: "user")

      {:ok, assign(socket, user: user, form: form, trigger_submit: false),
       temporary_assigns: [form: nil]}
    else
      {:ok,
       socket
       |> put_flash(:error, "Magic link is invalid or it has expired.")
       |> push_navigate(to: ~p"/users/log-in")}
    end
  end

  @impl true
  def handle_event("submit", %{"user" => params}, socket) do
    {:noreply, assign(socket, form: to_form(params, as: "user"), trigger_submit: true)}
  end
end
