defmodule Langu.Vocabulary do
  @moduledoc """
  The Vocabulary context. Manages translations (cached) and saved words with SM-2 spaced repetition.
  """

  import Ecto.Query
  alias Langu.Repo
  alias Langu.Vocabulary.{Translation, SavedWord}

  # --- Translations (global cache) ---

  def get_translation(word, source_language, target_language) do
    Repo.get_by(Translation,
      word: word,
      source_language: source_language,
      target_language: target_language
    )
  end

  def create_translation(attrs) do
    %Translation{}
    |> Translation.changeset(attrs)
    |> Repo.insert()
  end

  def get_or_create_translation(attrs) do
    case get_translation(attrs.word, attrs.source_language, attrs.target_language) do
      nil -> create_translation(attrs)
      translation -> {:ok, translation}
    end
  end

  # --- Saved Words ---

  def list_saved_words(user_id) do
    SavedWord
    |> where(user_id: ^user_id)
    |> preload(:translation)
    |> order_by(desc: :inserted_at)
    |> Repo.all()
  end

  def list_due_words(user_id) do
    now = DateTime.utc_now()

    SavedWord
    |> where(user_id: ^user_id)
    |> where([sw], is_nil(sw.next_review_at) or sw.next_review_at <= ^now)
    |> preload(:translation)
    |> Repo.all()
  end

  def save_word(user, translation, source \\ nil) do
    %SavedWord{}
    |> SavedWord.changeset(%{source_id: source && source.id})
    |> Ecto.Changeset.put_assoc(:user, user)
    |> Ecto.Changeset.put_assoc(:translation, translation)
    |> Repo.insert()
  end

  def unsave_word(user_id, translation_id) do
    SavedWord
    |> Repo.get_by(user_id: user_id, translation_id: translation_id)
    |> case do
      nil -> {:error, :not_found}
      saved_word -> Repo.delete(saved_word)
    end
  end

  def word_saved?(user_id, translation_id) do
    SavedWord
    |> where(user_id: ^user_id, translation_id: ^translation_id)
    |> Repo.exists?()
  end

  @doc """
  Reviews a word using the SM-2 algorithm.

  Quality is 0-5:
    0-2 = forgot (reset interval)
    3   = hard (minimum pass)
    4   = good
    5   = easy
  """
  def review_word(%SavedWord{} = saved_word, quality) when quality in 0..5 do
    {new_interval, new_ease, new_strength} = sm2(saved_word, quality)
    next_review = DateTime.add(DateTime.utc_now(), new_interval * 86_400, :second)

    saved_word
    |> SavedWord.changeset(%{
      interval_days: new_interval,
      ease_factor: new_ease,
      strength: new_strength,
      next_review_at: next_review,
      review_count: saved_word.review_count + 1
    })
    |> Repo.update()
  end

  defp sm2(saved_word, quality) do
    ease = saved_word.ease_factor
    new_ease = max(1.3, ease + (0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02)))

    {new_interval, new_strength} =
      if quality < 3 do
        {1, max(1, saved_word.strength - 1)}
      else
        interval =
          case saved_word.interval_days do
            i when i <= 1 -> 1
            i when i <= 6 -> 6
            i -> round(i * new_ease)
          end

        {interval, min(5, saved_word.strength + 1)}
      end

    {new_interval, new_ease, new_strength}
  end
end
