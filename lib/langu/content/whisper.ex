defmodule Langu.Content.Whisper do
  @moduledoc """
  Transcribes audio using the OpenAI Whisper API with word-level timestamps.
  """

  @whisper_url "https://api.openai.com/v1/audio/transcriptions"
  @max_file_size 25 * 1024 * 1024

  @doc """
  Transcribes an audio file and returns word-level segments.
  Returns `{:ok, segments}` or `{:error, reason}`.

  Each segment is `%{text: ..., start_time: ..., end_time: ..., position: ...}`.
  """
  def transcribe(audio_path, opts \\ []) do
    api_key = System.get_env("OPENAI_API_KEY")

    if is_nil(api_key) or api_key == "" do
      {:error, "OPENAI_API_KEY not set"}
    else
      file_size = File.stat!(audio_path).size

      if file_size > @max_file_size do
        # Auto-chunk large files with ffmpeg
        Langu.Content.AudioChunker.chunk_and_transcribe(audio_path, opts)
      else
        language = Keyword.get(opts, :language)
        do_transcribe(audio_path, api_key, language)
      end
    end
  end

  @doc """
  Transcribes a single audio file without size checking or chunking.
  Used by AudioChunker for individual chunks.
  """
  def transcribe_single(audio_path, opts \\ []) do
    api_key = System.get_env("OPENAI_API_KEY")

    if is_nil(api_key) or api_key == "" do
      {:error, "OPENAI_API_KEY not set"}
    else
      language = Keyword.get(opts, :language)
      do_transcribe(audio_path, api_key, language)
    end
  end

  defp do_transcribe(audio_path, api_key, language) do
    form_data =
      [
        {:file, audio_path},
        {:model, "whisper-1"},
        {:response_format, "verbose_json"},
        {:"timestamp_granularities[]", "word"}
      ]
      |> maybe_add_language(language)

    multipart = build_multipart(form_data, audio_path)

    case Req.post(@whisper_url,
           body: multipart.body,
           headers: [
             {"authorization", "Bearer #{api_key}"},
             {"content-type", multipart.content_type}
           ],
           receive_timeout: 300_000
         ) do
      {:ok, %{status: 200, body: body}} ->
        segments = parse_response(body)
        {:ok, segments}

      {:ok, %{status: status, body: body}} ->
        error = if is_map(body), do: get_in(body, ["error", "message"]) || inspect(body), else: inspect(body)
        {:error, "Whisper API error (#{status}): #{error}"}

      {:error, reason} ->
        {:error, "Whisper API request failed: #{inspect(reason)}"}
    end
  end

  defp maybe_add_language(form_data, nil), do: form_data
  defp maybe_add_language(form_data, lang), do: form_data ++ [{:language, lang}]

  defp build_multipart(form_data, audio_path) do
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

    parts =
      Enum.map(form_data, fn
        {:file, _path} ->
          "--#{boundary}\r\n" <>
            "Content-Disposition: form-data; name=\"file\"; filename=\"#{filename}\"\r\n" <>
            "Content-Type: #{mime}\r\n\r\n"
            |> then(&(&1 <> file_content <> "\r\n"))

        {key, value} ->
          "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{key}\"\r\n\r\n#{value}\r\n"
      end)

    body = Enum.join(parts) <> "--#{boundary}--\r\n"

    %{
      body: body,
      content_type: "multipart/form-data; boundary=#{boundary}"
    }
  end

  defp parse_response(%{"words" => words}) when is_list(words) do
    words
    |> Enum.with_index()
    |> Enum.map(fn {word, idx} ->
      %{
        text: word["word"] |> String.trim(),
        start_time: word["start"],
        end_time: word["end"],
        position: idx
      }
    end)
    |> Enum.reject(&(&1.text == ""))
  end

  defp parse_response(_), do: []
end
