defmodule Langu.Repo.Migrations.AddLevelToSources do
  use Ecto.Migration

  def change do
    alter table(:sources) do
      add :level, :string
    end

    create index(:sources, [:level])
  end
end
