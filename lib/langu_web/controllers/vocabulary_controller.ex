defmodule LanguWeb.VocabularyController do
  use LanguWeb, :controller

  alias Langu.Vocabulary.AnkiExport

  def export(conn, _params) do
    user_id = conn.assigns.current_scope.user.id

    case AnkiExport.generate_tsv(user_id) do
      {:ok, tsv, filename} ->
        conn
        |> put_resp_content_type("text/tab-separated-values")
        |> put_resp_header("content-disposition", ~s(attachment; filename="#{filename}"))
        |> send_resp(200, tsv)

      {:error, reason} ->
        conn
        |> put_flash(:error, reason)
        |> redirect(to: ~p"/practice")
    end
  end
end
