defmodule Langu.Repo do
  use Ecto.Repo,
    otp_app: :langu,
    adapter: Ecto.Adapters.Postgres
end
