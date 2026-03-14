defmodule Langu.Content.Segment do
  use Ecto.Schema
  import Ecto.Changeset

  schema "segments" do
    field :text, :string
    field :start_time, :float
    field :end_time, :float
    field :position, :integer

    belongs_to :transcript, Langu.Content.Transcript

    timestamps(type: :utc_datetime)
  end

  def changeset(segment, attrs) do
    segment
    |> cast(attrs, [:text, :start_time, :end_time, :position])
    |> validate_required([:text, :start_time, :end_time, :position])
  end
end
