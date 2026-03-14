defmodule Langu.Vocabulary.Translation do
  use Ecto.Schema
  import Ecto.Changeset

  schema "translations" do
    field :word, :string
    field :source_language, :string
    field :target_language, :string
    field :translation, :string
    field :pronunciation, :string
    field :grammar_notes, :string

    timestamps(type: :utc_datetime)
  end

  def changeset(translation, attrs) do
    translation
    |> cast(attrs, [:word, :source_language, :target_language, :translation, :pronunciation, :grammar_notes])
    |> validate_required([:word, :source_language, :target_language, :translation])
    |> unique_constraint([:word, :source_language, :target_language])
  end
end
