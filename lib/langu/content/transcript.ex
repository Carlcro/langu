defmodule Langu.Content.Transcript do
  use Ecto.Schema
  import Ecto.Changeset

  schema "transcripts" do
    field :language, :string
    field :status, :string, default: "pending"

    belongs_to :source, Langu.Content.Source
    has_many :segments, Langu.Content.Segment

    timestamps(type: :utc_datetime)
  end

  def changeset(transcript, attrs) do
    transcript
    |> cast(attrs, [:language, :status])
    |> validate_required([:language, :status])
    |> validate_inclusion(:status, ~w(pending processing completed failed))
  end
end
