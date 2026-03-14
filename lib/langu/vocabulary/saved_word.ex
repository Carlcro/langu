defmodule Langu.Vocabulary.SavedWord do
  use Ecto.Schema
  import Ecto.Changeset

  schema "saved_words" do
    field :strength, :integer, default: 1
    field :next_review_at, :utc_datetime
    field :interval_days, :integer, default: 1
    field :ease_factor, :float, default: 2.5
    field :review_count, :integer, default: 0

    belongs_to :user, Langu.Accounts.User
    belongs_to :translation, Langu.Vocabulary.Translation
    belongs_to :source, Langu.Content.Source

    timestamps(type: :utc_datetime)
  end

  def changeset(saved_word, attrs) do
    saved_word
    |> cast(attrs, [:strength, :next_review_at, :interval_days, :ease_factor, :review_count, :source_id])
    |> validate_required([:strength, :interval_days, :ease_factor, :review_count])
    |> validate_number(:strength, greater_than_or_equal_to: 1, less_than_or_equal_to: 5)
    |> unique_constraint([:user_id, :translation_id])
  end
end
