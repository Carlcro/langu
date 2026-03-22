defmodule Langu.Vocabulary.Translator do
  @moduledoc """
  Translates words using the Claude API with context-aware prompts.
  Returns translation, pronunciation, and grammar notes.
  """

  @api_url "https://api.anthropic.com/v1/messages"
  @model "claude-haiku-4-5-20251001"

  @doc """
  Translates a word from source_language to target_language.
  Uses surrounding context for better accuracy.
  Returns `{:ok, %{translation: ..., pronunciation: ..., grammar_notes: ...}}` or `{:error, reason}`.
  """
  def translate(word, source_language, target_language, context \\ nil) do
    api_key = System.get_env("CLAUDE_API_KEY")

    if is_nil(api_key) or api_key == "" do
      {:error, "CLAUDE_API_KEY not set"}
    else
      do_translate(word, source_language, target_language, context, api_key)
    end
  end

  defp do_translate(word, source_language, target_language, context, api_key) do
    context_hint =
      if context do
        " The word appears in this context: \"#{context}\""
      else
        ""
      end

    prompt = """
    Translate the #{source_language} word "#{word}" to #{target_language}.#{context_hint}

    Respond in JSON with exactly these fields:
    - "translation": the #{target_language} translation (most common meaning in context)
    - "pronunciation": IPA pronunciation of the original #{source_language} word
    - "grammar_notes": brief grammar info (part of speech, gender if applicable, conjugation form if verb)

    Respond with ONLY the JSON object, no markdown.
    """

    body = %{
      "model" => @model,
      "system" => "You are a language learning assistant. Respond only with valid JSON.",
      "messages" => [
        %{"role" => "user", "content" => prompt}
      ],
      "temperature" => 0.1,
      "max_tokens" => 256
    }

    case Req.post(@api_url,
           json: body,
           headers: [
             {"x-api-key", api_key},
             {"anthropic-version", "2023-06-01"}
           ],
           receive_timeout: 30_000
         ) do
      {:ok, %{status: 200, body: resp}} ->
        content = get_in(resp, ["content", Access.at(0), "text"]) || ""
        parse_translation(content)

      {:ok, %{status: status, body: resp}} ->
        error = get_in(resp, ["error", "message"]) || inspect(resp)
        {:error, "API error (#{status}): #{error}"}

      {:error, reason} ->
        {:error, "Request failed: #{inspect(reason)}"}
    end
  end

  defp parse_translation(content) do
    json_str =
      content
      |> String.replace(~r/```json\s*/, "")
      |> String.replace(~r/```\s*/, "")
      |> String.trim()

    case Jason.decode(json_str) do
      {:ok, data} ->
        {:ok,
         %{
           translation: data["translation"] || "",
           pronunciation: data["pronunciation"] || "",
           grammar_notes: data["grammar_notes"] || ""
         }}

      {:error, _} ->
        {:error, "Failed to parse translation response"}
    end
  end
end
