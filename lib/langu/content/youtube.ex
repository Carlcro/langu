defmodule Langu.Content.YouTube do
  @moduledoc """
  Fetches YouTube video metadata and audio using yt-dlp,
  then transcribes with ElevenLabs Scribe for accurate word-level timestamps.
  """

  alias Langu.Content.Whisper

  @doc """
  Fetches video metadata, downloads audio, and transcribes with Whisper.
  Returns `{:ok, %{title: ..., duration: ..., language: ..., segments: [...]}}` or `{:error, reason}`.
  """
  def fetch_video_with_captions(video_id) do
    tmp_dir = Path.join(System.tmp_dir!(), "langu_yt_#{video_id}_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp_dir)
    info_path = Path.join(tmp_dir, "info.json")
    audio_template = Path.join(tmp_dir, "audio")

    python_script = """
    import json, sys, os
    import yt_dlp

    video_id = sys.argv[1]
    info_path = sys.argv[2]
    audio_template = sys.argv[3]

    # Step 1: Get video info
    info_opts = {'skip_download': True, 'quiet': True, 'no_warnings': True}
    with yt_dlp.YoutubeDL(info_opts) as ydl:
        info = ydl.extract_info(f'https://www.youtube.com/watch?v={video_id}', download=False)

    title = info.get('title')
    duration = info.get('duration')
    language = info.get('language') or 'en'

    # Step 2: Download audio only (smallest audio format)
    audio_opts = {
        'format': 'bestaudio[ext=m4a]/bestaudio[ext=webm]/bestaudio',
        'quiet': True,
        'no_warnings': True,
        'outtmpl': audio_template + '.%(ext)s',
    }
    with yt_dlp.YoutubeDL(audio_opts) as ydl2:
        ydl2.download([f'https://www.youtube.com/watch?v={video_id}'])

    # Find the downloaded audio file
    tmp_dir = os.path.dirname(audio_template)
    audio_file = None
    for f in os.listdir(tmp_dir):
        if f.startswith('audio.') and not f.endswith('.json'):
            audio_file = os.path.join(tmp_dir, f)
            break

    result = {
        'title': title,
        'duration': duration,
        'language': language,
        'audio_file': audio_file,
    }
    with open(info_path, 'w', encoding='utf-8') as f:
        json.dump(result, f, ensure_ascii=False)
    """

    script_path = Path.join(tmp_dir, "fetch.py")
    File.write!(script_path, python_script)

    try do
      {output, exit_code} =
        System.cmd(python_cmd(), [script_path, video_id, info_path, audio_template],
          stderr_to_stdout: true
        )

      if exit_code != 0 do
        {:error, "yt-dlp failed: #{String.slice(output, 0, 300)}"}
      else
        with {:ok, json} <- File.read(info_path),
             {:ok, data} <- Jason.decode(json),
             audio_file when not is_nil(audio_file) <- data["audio_file"] do
          # Transcribe with Whisper
          case Whisper.transcribe(audio_file, language: data["language"]) do
            {:ok, segments} ->
              {:ok,
               %{
                 title: data["title"],
                 duration: data["duration"],
                 language: data["language"],
                 segments: segments
               }}

            {:error, reason} ->
              {:error, "Whisper transcription failed: #{reason}"}
          end
        else
          nil -> {:error, "Audio download failed — no audio file found"}
          {:error, reason} -> {:error, "Failed to read video info: #{inspect(reason)}"}
        end
      end
    after
      File.rm_rf(tmp_dir)
    end
  end

  @doc """
  Extracts the video ID from a YouTube URL.
  """
  def extract_video_id(url) do
    cond do
      String.contains?(url, "youtu.be/") ->
        url |> String.split("youtu.be/") |> List.last() |> String.split("?") |> List.first()

      String.contains?(url, "v=") ->
        url |> String.split("v=") |> List.last() |> String.split("&") |> List.first()

      true ->
        nil
    end
  end

  # Use python3 on Linux (Docker/production), python on Windows (dev)
  defp python_cmd do
    case System.find_executable("python3") do
      nil -> "python"
      path -> path
    end
  end
end
