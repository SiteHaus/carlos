defmodule Carlos.Repo.Migrations.RemovePlayerAvatars do
  use Ecto.Migration

  # Avatars on the board were tried and dropped (too hard to read), names are back.
  def change do
    alter table(:players) do
      remove :avatar_hash, :string
      remove :emoji_name, :string
      remove :emoji_id, :integer
      remove :avatar_checked_at, :utc_datetime
    end
  end
end
