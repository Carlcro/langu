defmodule Langu.Repo.Migrations.CreateVocabularyTables do
  use Ecto.Migration

  def change do
    create table(:translations) do
      add :word, :string, null: false
      add :source_language, :string, null: false
      add :target_language, :string, null: false
      add :translation, :string, null: false
      add :pronunciation, :string
      add :grammar_notes, :text

      timestamps(type: :utc_datetime)
    end

    create unique_index(:translations, [:word, :source_language, :target_language])

    create table(:saved_words) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :translation_id, references(:translations, on_delete: :restrict), null: false
      add :source_id, references(:sources, on_delete: :nilify_all)
      add :strength, :integer, null: false, default: 1
      add :next_review_at, :utc_datetime
      add :interval_days, :integer, null: false, default: 1
      add :ease_factor, :float, null: false, default: 2.5
      add :review_count, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:saved_words, [:user_id, :translation_id])
    create index(:saved_words, [:user_id])
    create index(:saved_words, [:user_id, :next_review_at])
  end
end
