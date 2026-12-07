defmodule Carlos.Repo.Migrations.AddAvatarsAndBoardPages do
  use Ecto.Migration

  def up do
    # Each player's profile picture, uploaded as a small app emoji for the picks board.
    alter table(:players) do
      add :avatar_hash, :string
      add :emoji_name, :string
      add :emoji_id, :integer
      add :avatar_checked_at, :utc_datetime
    end

    # A board can span several messages once it outgrows Discord's text limit.
    create table(:board_messages) do
      add :season, :integer, null: false
      add :season_type, :integer, null: false
      add :week, :integer, null: false
      add :position, :integer, null: false
      add :channel_id, :integer, null: false
      add :message_id, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:board_messages, [:season, :season_type, :week, :position])

    execute """
    INSERT INTO board_messages
      (season, season_type, week, position, channel_id, message_id, inserted_at, updated_at)
    SELECT season, season_type, week, 0, channel_id, message_id, inserted_at, updated_at
    FROM boards
    """

    drop table(:boards)
  end

  def down do
    raise Ecto.MigrationError, "not reversible"
  end
end
