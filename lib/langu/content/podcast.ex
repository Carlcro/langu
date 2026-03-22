defmodule Langu.Content.Podcast do
  @moduledoc """
  Downloads podcast audio from a URL and transcribes with ElevenLabs Scribe.
  """

  alias Langu.Content.Whisper

  @max_file_size 3 * 1024 * 1024 * 1024

  @doc """
  Downloads audio from a URL, saves to dest_path, and transcribes.
  Returns `{:ok, %{title: ..., language: ..., segments: ...}}` or `{:error, reason}`.
  """
  def fetch_and_transcribe(url, dest_path) do
    with :ok <- download(url, dest_path),
         :ok <- validate_size(dest_path),
         {:ok, segments} <- Whisper.transcribe(dest_path) do
      title = title_from_url(url)
      language = detect_language(segments)
      {:ok, %{title: title, language: language, segments: segments}}
    end
  end

  @doc """
  Processes an already-uploaded file. Validates size and transcribes.
  """
  def process_upload(audio_path) do
    with :ok <- validate_size(audio_path),
         {:ok, segments} <- Whisper.transcribe(audio_path) do
      language = detect_language(segments)
      {:ok, %{language: language, segments: segments}}
    end
  end

  defp download(url, dest_path) do
    File.mkdir_p!(Path.dirname(dest_path))

    case Req.get(url, into: File.stream!(dest_path), receive_timeout: 300_000) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status}} -> {:error, "Download failed with status #{status}"}
      {:error, reason} -> {:error, "Download failed: #{inspect(reason)}"}
    end
  end

  defp validate_size(path) do
    case File.stat(path) do
      {:ok, %{size: size}} when size > @max_file_size ->
        {:error, "Audio file too large (#{div(size, 1_048_576)}MB). Max 3GB."}

      {:ok, _} ->
        :ok

      {:error, reason} ->
        {:error, "Cannot read file: #{inspect(reason)}"}
    end
  end

  defp title_from_url(url) do
    uri = URI.parse(url)

    (uri.path || "")
    |> Path.basename()
    |> Path.rootname()
    |> URI.decode()
    |> case do
      "" -> uri.host || "Podcast"
      name -> name
    end
  end

  defp detect_language([]), do: "en"
  defp detect_language(_segments), do: nil

  @doc """
  Returns the destination path for storing a podcast audio file.
  """
  def audio_dest_path(source_id, extension) do
    dir = Path.join([:code.priv_dir(:langu) |> to_string(), "static", "uploads", "audio"])
    File.mkdir_p!(dir)
    Path.join(dir, "source_#{source_id}.#{extension}")
  end

  @doc """
  Returns the URL path for serving a podcast audio file.
  """
  def audio_url_path(source_id, extension) do
    "/uploads/audio/source_#{source_id}.#{extension}"
  end
end
