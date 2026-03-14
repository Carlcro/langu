defmodule Langu.Repo.Migrations.CreateContentTables do
  use Ecto.Migration

  def change do
    create table(:sources) do
      add :url, :string, null: false
      add :type, :string, null: false
      add :title, :string
      add :description, :text
      add :duration, :integer
      add :language, :string
      add :thumbnail_url, :string
      add :user_id, references(:users, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:sources, [:url])
    create index(:sources, [:user_id])

    create table(:transcripts) do
      add :language, :string, null: false
      add :status, :string, null: false, default: "pending"
      add :source_id, references(:sources, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:transcripts, [:source_id])

    create table(:segments) do
      add :text, :string, null: false
      add :start_time, :float, null: false
      add :end_time, :float, null: false
      add :position, :integer, null: false
      add :transcript_id, references(:transcripts, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:segments, [:transcript_id])
    create index(:segments, [:transcript_id, :position])
  end
end
