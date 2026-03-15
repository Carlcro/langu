defmodule Langu.Vocabulary.AnkiExport do
  @moduledoc """
  Exports saved vocabulary as a TSV file compatible with Anki import.
  Each row: front (word) <TAB> back (translation, pronunciation, grammar notes).
  """

  alias Langu.Vocabulary

  @doc """
  Generates a TSV string of all saved words for a user.
  Returns `{:ok, tsv_string, filename}` or `{:error, reason}`.
  """
  def generate_tsv(user_id) do
    words = Vocabulary.list_saved_words(user_id)

    if words == [] do
      {:error, "No saved words to export"}
    else
      tsv =
        words
        |> Enum.map(fn saved_word ->
          t = saved_word.translation
          front = t.word
          back = build_back(t)
          "#{escape(front)}\t#{escape(back)}"
        end)
        |> Enum.join("\n")

      date = Date.utc_today() |> Date.to_iso8601()
      filename = "langu_deck_#{date}.txt"

      {:ok, tsv, filename}
    end
  end

  defp build_back(translation) do
    parts = [
      "<b>#{html_escape(translation.translation)}</b>",
      if(translation.pronunciation && translation.pronunciation != "",
        do: "<i>#{html_escape(translation.pronunciation)}</i>"),
      if(translation.grammar_notes && translation.grammar_notes != "",
        do: "<small>#{html_escape(translation.grammar_notes)}</small>")
    ]

    parts
    |> Enum.reject(&is_nil/1)
    |> Enum.join("<br>")
  end

  defp escape(text) do
    text
    |> String.replace("\t", " ")
    |> String.replace("\n", " ")
  end

  defp html_escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
  end
end
