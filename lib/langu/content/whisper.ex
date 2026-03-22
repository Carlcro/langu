defmodule Langu.Content.Whisper do
  @moduledoc """
  Transcribes audio using ElevenLabs Scribe v2 with word-level timestamps.
  Supports files up to 3GB without chunking.
  """

  @scribe_url "https://api.elevenlabs.io/v1/speech-to-text"

  @doc """
  Transcribes an audio file and returns word-level segments.
  Returns `{:ok, segments}` or `{:error, reason}`.

  Each segment is `%{text: ..., start_time: ..., end_time: ..., position: ...}`.
  """
  def transcribe(audio_path, opts \\ []) do
    api_key = System.get_env("ELEVENLABS_API_KEY")

    if is_nil(api_key) or api_key == "" do
      {:error, "ELEVENLABS_API_KEY not set"}
    else
      language = Keyword.get(opts, :language)
      do_transcribe(audio_path, api_key, language)
    end
  end

  defp do_transcribe(audio_path, api_key, language) do
    form_fields =
      [
        {"model_id", "scribe_v2"},
        {"timestamps_granularity", "word"},
        {"tag_audio_events", "false"}
      ]
      |> maybe_add_language(language)

    multipart = build_multipart(form_fields, audio_path)

    case Req.post(@scribe_url,
           body: multipart.body,
           headers: [
             {"xi-api-key", api_key},
             {"content-type", multipart.content_type}
           ],
           receive_timeout: 600_000
         ) do
      {:ok, %{status: 200, body: body}} ->
        segments = parse_response(body)
        {:ok, segments}

      {:ok, %{status: status, body: body}} ->
        error = if is_map(body), do: inspect(body), else: inspect(body)
        {:error, "Scribe API error (#{status}): #{error}"}

      {:error, reason} ->
        {:error, "Scribe API request failed: #{inspect(reason)}"}
    end
  end

  defp maybe_add_language(fields, nil), do: fields
  defp maybe_add_language(fields, lang), do: fields ++ [{"language_code", lang}]

  defp build_multipart(form_fields, audio_path) do
    boundary = "----FormBoundary#{:crypto.strong_rand_bytes(16) |> Base.encode16()}"
    filename = Path.basename(audio_path)
    ext = Path.extname(audio_path) |> String.trim_leading(".")

    mime =
      case ext do
        "m4a" -> "audio/mp4"
        "webm" -> "audio/webm"
        "mp3" -> "audio/mpeg"
        "wav" -> "audio/wav"
        "ogg" -> "audio/ogg"
        "flac" -> "audio/flac"
        _ -> "application/octet-stream"
      end

    file_content = File.read!(audio_path)

    # File part
    file_part =
      "--#{boundary}\r\n" <>
        "Content-Disposition: form-data; name=\"file\"; filename=\"#{filename}\"\r\n" <>
        "Content-Type: #{mime}\r\n\r\n" <>
        file_content <> "\r\n"

    # Field parts
    field_parts =
      Enum.map_join(form_fields, fn {key, value} ->
        "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{key}\"\r\n\r\n#{value}\r\n"
      end)

    body = file_part <> field_parts <> "--#{boundary}--\r\n"

    %{
      body: body,
      content_type: "multipart/form-data; boundary=#{boundary}"
    }
  end

  defp parse_response(%{"words" => words}) when is_list(words) do
    words
    |> Enum.filter(fn w -> w["type"] == "word" end)
    |> Enum.with_index()
    |> Enum.map(fn {word, idx} ->
      %{
        text: word["text"] |> String.trim(),
        start_time: word["start"],
        end_time: word["end"],
        position: idx
      }
    end)
    |> Enum.reject(&(&1.text == ""))
  end

  defp parse_response(_), do: []
end
