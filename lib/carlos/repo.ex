defmodule Carlos.Repo do
  use Ecto.Repo, otp_app: :carlos, adapter: Ecto.Adapters.SQLite3
end
