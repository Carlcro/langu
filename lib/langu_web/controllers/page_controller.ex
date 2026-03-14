defmodule LanguWeb.PageController do
  use LanguWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
