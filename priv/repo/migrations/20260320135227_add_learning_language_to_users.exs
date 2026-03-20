defmodule Langu.Repo.Migrations.AddLearningLanguageToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :learning_language, :string, null: false, default: "fr"
    end
  end
end
