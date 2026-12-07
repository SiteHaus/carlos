defmodule Carlos.Repo.Migrations.CreateBoards do
  use Ecto.Migration

  def change do
    # The week's public picks board, reposted at the bottom of the channel on each lock-in.
    create table(:boards) do
      add :season, :integer, null: false
      add :season_type, :integer, null: false
      add :week, :integer, null: false
      add :channel_id, :integer, null: false
      add :message_id, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:boards, [:season, :season_type, :week])
  end
end
