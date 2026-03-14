defmodule LanguWeb.PageController do
  use LanguWeb, :controller

  def home(conn, _params) do
    if conn.assigns[:current_scope] do
      redirect(conn, to: ~p"/library")
    else
      render(conn, :home)
    end
  end
end
