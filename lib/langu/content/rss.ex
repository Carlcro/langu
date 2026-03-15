defmodule Langu.Content.RSS do
  @moduledoc """
  Fetches and parses podcast RSS feeds, extracting episode metadata and audio URLs.
  """

  @doc """
  Fetches an RSS feed URL and returns a list of episodes.
  Each episode is a map with :title, :audio_url, :duration, :description, :published.
  """
  def fetch_episodes(feed_url) do
    case Req.get(feed_url, receive_timeout: 15_000) do
      {:ok, %{status: 200, body: body}} ->
        episodes = parse_feed(body)

        if episodes == [] do
          {:error, "No episodes with audio found in this feed."}
        else
          {:ok, episodes}
        end

      {:ok, %{status: status}} ->
        {:error, "Failed to fetch feed (HTTP #{status})"}

      {:error, reason} ->
        {:error, "Failed to fetch feed: #{inspect(reason)}"}
    end
  end

  defp parse_feed(xml) when is_binary(xml) do
    # Simple regex-based XML parsing for podcast RSS feeds
    # Extract <item> blocks
    Regex.scan(~r/<item>(.*?)<\/item>/s, xml)
    |> Enum.map(fn [_, item_xml] -> parse_item(item_xml) end)
    |> Enum.filter(& &1.audio_url)
    |> Enum.take(50)
  end

  defp parse_item(xml) do
    %{
      title: extract_tag(xml, "title"),
      audio_url: extract_enclosure_url(xml),
      duration: extract_tag(xml, "itunes:duration"),
      description: extract_tag(xml, "itunes:summary") || extract_tag(xml, "description"),
      published: extract_tag(xml, "pubDate")
    }
  end

  defp extract_tag(xml, tag) do
    case Regex.run(~r/<#{Regex.escape(tag)}[^>]*><!\[CDATA\[(.*?)\]\]><\/#{Regex.escape(tag)}>/s, xml) do
      [_, content] -> String.trim(content)
      nil ->
        case Regex.run(~r/<#{Regex.escape(tag)}[^>]*>(.*?)<\/#{Regex.escape(tag)}>/s, xml) do
          [_, content] -> content |> String.trim() |> decode_entities()
          nil -> nil
        end
    end
  end

  defp extract_enclosure_url(xml) do
    case Regex.run(~r/<enclosure[^>]+url="([^"]+)"/, xml) do
      [_, url] -> url
      nil -> nil
    end
  end

  defp decode_entities(str) do
    str
    |> String.replace("&amp;", "&")
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&quot;", "\"")
    |> String.replace("&#39;", "'")
    |> String.replace("&apos;", "'")
  end

  @doc """
  Returns true if the URL looks like a podcast RSS feed.
  """
  def rss_feed?(url) do
    uri = URI.parse(url)
    path = uri.path || ""

    String.ends_with?(path, ".xml") or
      String.ends_with?(path, ".rss") or
      String.ends_with?(path, "/feed") or
      String.contains?(url, "feed") or
      String.contains?(url, "/rss") or
      String.contains?(url, "feeds.") or
      String.contains?(url, "anchor.fm")
  end
end
