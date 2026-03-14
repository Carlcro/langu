defmodule Langu.Content.YouTube do
  @moduledoc """
  Fetches YouTube video metadata and captions via the Innertube API.
  No API key required.
  """

  @innertube_url "https://www.youtube.com/youtubei/v1/player?prettyPrint=false"
  @user_agent "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"

  @doc """
  Fetches caption tracks and video metadata for a YouTube video.
  Returns `{:ok, %{title: ..., duration: ..., caption_tracks: [...]}}` or `{:error, reason}`.
  """
  def fetch_video_info(video_id) do
    body = %{
      "context" => %{
        "client" => %{
          "clientName" => "WEB",
          "clientVersion" => "2.20240101.00.00"
        }
      },
      "videoId" => video_id
    }

    case Req.post(@innertube_url, json: body, headers: [{"user-agent", @user_agent}]) do
      {:ok, %{status: 200, body: resp}} ->
        title = get_in(resp, ["videoDetails", "title"])
        duration = get_in(resp, ["videoDetails", "lengthSeconds"])

        duration =
          case duration do
            s when is_binary(s) -> String.to_integer(s)
            _ -> nil
          end

        tracks =
          get_in(resp, ["captions", "playerCaptionsTracklistRenderer", "captionTracks"]) || []

        caption_tracks =
          Enum.map(tracks, fn track ->
            %{
              base_url: track["baseUrl"],
              language_code: track["languageCode"],
              name: get_in(track, ["name", "simpleText"]),
              kind: track["kind"],
              is_asr: track["kind"] == "asr"
            }
          end)

        {:ok, %{title: title, duration: duration, caption_tracks: caption_tracks}}

      {:ok, %{status: status}} ->
        {:error, "YouTube API returned status #{status}"}

      {:error, reason} ->
        {:error, "Failed to fetch video info: #{inspect(reason)}"}
    end
  end

  @doc """
  Downloads captions from a caption track URL in JSON3 format.
  Returns `{:ok, segments}` where each segment has `:text`, `:start_time`, `:end_time`.
  Times are in seconds (float).
  """
  def fetch_captions(base_url) do
    url = base_url <> "&fmt=json3"

    case Req.get(url, headers: [{"user-agent", @user_agent}]) do
      {:ok, %{status: 200, body: body}} ->
        segments = parse_json3(body)
        {:ok, segments}

      {:ok, %{status: status}} ->
        {:error, "Caption download returned status #{status}"}

      {:error, reason} ->
        {:error, "Failed to download captions: #{inspect(reason)}"}
    end
  end

  defp parse_json3(%{"events" => events}) do
    events
    |> Enum.filter(&Map.has_key?(&1, "segs"))
    |> Enum.flat_map(&parse_event/1)
    |> Enum.with_index()
    |> Enum.map(fn {seg, idx} -> Map.put(seg, :position, idx) end)
  end

  defp parse_json3(_), do: []

  defp parse_event(event) do
    start_ms = event["tStartMs"] || 0
    duration_ms = event["dDurationMs"] || 0
    segs = event["segs"] || []

    segs
    |> Enum.map(fn seg ->
      text = (seg["utf8"] || "") |> String.trim()
      offset_ms = seg["tOffsetMs"] || 0
      word_start_ms = start_ms + offset_ms

      %{
        text: text,
        start_time: word_start_ms / 1000.0,
        end_time: (word_start_ms + duration_ms) / 1000.0
      }
    end)
    |> Enum.reject(&(&1.text == "" or &1.text == "\n"))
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

  @doc """
  Picks the best caption track — prefers manual captions over ASR,
  and the requested language if available.
  """
  def pick_caption_track(tracks, preferred_language \\ nil) do
    # Try preferred language first (manual, then ASR)
    if preferred_language do
      manual =
        Enum.find(tracks, fn t ->
          t.language_code == preferred_language && !t.is_asr
        end)

      asr =
        Enum.find(tracks, fn t ->
          t.language_code == preferred_language && t.is_asr
        end)

      manual || asr
    end ||
      # Fallback: first manual track, then first ASR track
      Enum.find(tracks, &(!&1.is_asr)) ||
      Enum.find(tracks, & &1.is_asr)
  end
end
