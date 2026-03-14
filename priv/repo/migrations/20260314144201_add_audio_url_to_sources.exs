defmodule Langu.Repo.Migrations.AddAudioUrlToSources do
  use Ecto.Migration

  def change do
    alter table(:sources) do
      add :audio_url, :string
    end
  end
end
