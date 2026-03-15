defmodule Langu.Content.AudioChunker do
  @moduledoc """
  Splits large audio files into chunks under 24MB, transcribes each with Whisper,
  and merges the word-level timestamps with correct offsets.
  """

  alias Langu.Content.Whisper

  @max_chunk_size 24 * 1024 * 1024

  @doc """
  Transcribes a large audio file by splitting it into chunks.
  Returns `{:ok, segments}` or `{:error, reason}`.
  """
  def chunk_and_transcribe(audio_path, opts \\ []) do
    tmp_dir = Path.join(System.tmp_dir!(), "langu_chunks_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp_dir)

    try do
      file_size = File.stat!(audio_path).size
      duration = get_duration(audio_path)

      # Calculate chunk duration so each chunk is under 24MB
      chunk_duration = max(60, floor(duration * @max_chunk_size / file_size))

      # Split into chunks
      chunk_files = split_audio(audio_path, chunk_duration, tmp_dir)

      # Transcribe each chunk in sequence (to avoid rate limits)
      {all_segments, _} =
        Enum.reduce(chunk_files, {[], 0.0}, fn chunk_path, {acc, offset} ->
          chunk_dur = get_duration(chunk_path)

          case Whisper.transcribe_single(chunk_path, opts) do
            {:ok, segments} ->
              # Offset timestamps and renumber positions
              offset_segments =
                segments
                |> Enum.map(fn seg ->
                  %{
                    seg
                    | start_time: seg.start_time + offset,
                      end_time: seg.end_time + offset,
                      position: length(acc) + seg.position
                  }
                end)

              # Renumber positions sequentially
              numbered =
                Enum.with_index(offset_segments, length(acc))
                |> Enum.map(fn {seg, pos} -> %{seg | position: pos} end)

              {acc ++ numbered, offset + chunk_dur}

            {:error, reason} ->
              throw({:transcribe_error, reason})
          end
        end)

      {:ok, all_segments}
    catch
      {:transcribe_error, reason} -> {:error, reason}
    after
      File.rm_rf!(tmp_dir)
    end
  end

  @doc """
  Returns the duration of an audio file in seconds using ffprobe.
  """
  def get_duration(audio_path) do
    case System.cmd("ffprobe", [
           "-v", "error",
           "-show_entries", "format=duration",
           "-of", "default=noprint_wrappers=1:nokey=1",
           audio_path
         ], stderr_to_stdout: true) do
      {output, 0} ->
        output |> String.trim() |> String.to_float()

      _ ->
        # Fallback estimate based on file size (~128kbps)
        File.stat!(audio_path).size / (128 * 1024 / 8)
    end
  end

  defp split_audio(audio_path, chunk_duration, tmp_dir) do
    ext = Path.extname(audio_path)
    output_pattern = Path.join(tmp_dir, "chunk_%03d#{ext}")

    {_, 0} =
      System.cmd("ffmpeg", [
        "-y",
        "-i", audio_path,
        "-f", "segment",
        "-segment_time", "#{chunk_duration}",
        "-c", "copy",
        "-reset_timestamps", "1",
        output_pattern
      ], stderr_to_stdout: true)

    # List chunk files in order
    tmp_dir
    |> File.ls!()
    |> Enum.filter(&String.starts_with?(&1, "chunk_"))
    |> Enum.sort()
    |> Enum.map(&Path.join(tmp_dir, &1))
  end
end
