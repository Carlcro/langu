defmodule Langu.Content.LevelDetector do
  @moduledoc """
  Detects CEFR level (A1-C2) of content by analyzing transcript text with Claude.
  """

  @api_url "https://api.anthropic.com/v1/messages"
  @model "claude-haiku-4-5-20251001"

  @doc """
  Analyzes transcript segments and returns a CEFR level string (A1, A2, B1, B2, C1, C2).
  Takes a sample of the transcript to keep costs low.
  """
  def detect(segments) when is_list(segments) do
    api_key = System.get_env("CLAUDE_API_KEY")

    if is_nil(api_key) or api_key == "" do
      {:error, "CLAUDE_API_KEY not set"}
    else
      text = sample_text(segments)
      do_detect(text, api_key)
    end
  end

  defp sample_text(segments) do
    segments
    |> Enum.map(fn
      %{text: text} -> text
      map when is_map(map) -> Map.get(map, :text, "")
    end)
    |> Enum.join(" ")
    |> String.slice(0, 2000)
  end

  defp do_detect(text, api_key) do
    prompt = """
    Analyze this transcript excerpt and determine its CEFR language level.
    Respond with ONLY one of: A1, A2, B1, B2, C1, C2

    Consider: vocabulary complexity, sentence structure, grammar constructs,
    topic abstraction level, and speaking speed indicators.

    Transcript:
    \"\"\"
    #{text}
    \"\"\"
    """

    body = %{
      "model" => @model,
      "system" => "You are a language proficiency assessor. Respond with only the CEFR level code (A1, A2, B1, B2, C1, or C2). Nothing else.",
      "messages" => [
        %{"role" => "user", "content" => prompt}
      ],
      "temperature" => 0.1,
      "max_tokens" => 5
    }

    case Req.post(@api_url,
           json: body,
           headers: [
             {"x-api-key", api_key},
             {"anthropic-version", "2023-06-01"}
           ],
           receive_timeout: 15_000
         ) do
      {:ok, %{status: 200, body: resp}} ->
        content =
          get_in(resp, ["content", Access.at(0), "text"])
          |> to_string()
          |> String.trim()
          |> String.upcase()

        if content in ~w(A1 A2 B1 B2 C1 C2) do
          {:ok, content}
        else
          {:ok, "B1"}
        end

      {:ok, %{status: status}} ->
        {:error, "API error (#{status})"}

      {:error, reason} ->
        {:error, "Request failed: #{inspect(reason)}"}
    end
  end
end
