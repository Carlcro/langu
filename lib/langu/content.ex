defmodule Langu.Content do
  @moduledoc """
  The Content context. Manages sources (YouTube/podcast), transcripts, and segments.
  """

  import Ecto.Query
  alias Langu.Repo
  alias Langu.Content.{Source, Transcript, Segment}

  # --- Sources ---

  def list_sources(user_id) do
    Source
    |> where(user_id: ^user_id)
    |> order_by(desc: :inserted_at)
    |> Repo.all()
  end

  def list_all_sources(filters \\ %{}) do
    Source
    |> apply_filters(filters)
    |> order_by(desc: :inserted_at)
    |> preload(:user)
    |> Repo.all()
  end

  defp apply_filters(query, filters) do
    query
    |> maybe_filter_language(filters)
    |> maybe_filter_level(filters)
    |> maybe_filter_type(filters)
  end

  defp maybe_filter_language(query, %{language: lang}) when is_binary(lang) and lang != "" do
    where(query, language: ^lang)
  end

  defp maybe_filter_language(query, _), do: query

  defp maybe_filter_level(query, %{level: level}) when level in ~w(A1 A2 B1 B2 C1 C2) do
    where(query, level: ^level)
  end

  defp maybe_filter_level(query, _), do: query

  defp maybe_filter_type(query, %{type: type}) when type in ~w(youtube podcast ai) do
    where(query, type: ^type)
  end

  defp maybe_filter_type(query, _), do: query

  def get_source!(id), do: Repo.get!(Source, id)

  def get_source_by_url(url), do: Repo.get_by(Source, url: url)

  def create_source(user, attrs) do
    %Source{}
    |> Source.changeset(attrs)
    |> Ecto.Changeset.put_assoc(:user, user)
    |> Repo.insert()
  end

  def update_source(%Source{} = source, attrs) do
    source
    |> Source.changeset(attrs)
    |> Repo.update()
  end

  def delete_source(%Source{} = source), do: Repo.delete(source)

  # --- Transcripts ---

  def get_transcript_for_source(source_id) do
    Transcript
    |> where(source_id: ^source_id)
    |> Repo.one()
  end

  def create_transcript(source, attrs) do
    %Transcript{}
    |> Transcript.changeset(attrs)
    |> Ecto.Changeset.put_assoc(:source, source)
    |> Repo.insert()
  end

  def update_transcript(%Transcript{} = transcript, attrs) do
    transcript
    |> Transcript.changeset(attrs)
    |> Repo.update()
  end

  # --- Segments ---

  def list_segments(transcript_id) do
    Segment
    |> where(transcript_id: ^transcript_id)
    |> order_by(:position)
    |> Repo.all()
  end

  def insert_segments(transcript, segments_attrs) do
    now = DateTime.utc_now(:second)

    entries =
      Enum.map(segments_attrs, fn attrs ->
        attrs
        |> Map.put(:transcript_id, transcript.id)
        |> Map.put(:inserted_at, now)
        |> Map.put(:updated_at, now)
      end)

    Repo.insert_all(Segment, entries)
  end
end
