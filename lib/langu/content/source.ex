defmodule Langu.Content.Source do
  use Ecto.Schema
  import Ecto.Changeset

  schema "sources" do
    field :url, :string
    field :type, :string
    field :title, :string
    field :description, :string
    field :duration, :integer
    field :language, :string
    field :thumbnail_url, :string
    field :audio_url, :string
    field :level, :string

    belongs_to :user, Langu.Accounts.User
    has_one :transcript, Langu.Content.Transcript

    timestamps(type: :utc_datetime)
  end

  def changeset(source, attrs) do
    source
    |> cast(attrs, [:url, :type, :title, :description, :duration, :language, :thumbnail_url, :audio_url, :level])
    |> validate_required([:url, :type])
    |> validate_inclusion(:type, ~w(youtube podcast ai))
    |> unique_constraint(:url)
  end
end
