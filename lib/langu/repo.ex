defmodule Langu.Repo do
  use Ecto.Repo,
    otp_app: :langu,
    adapter: Ecto.Adapters.SQLite3
end
