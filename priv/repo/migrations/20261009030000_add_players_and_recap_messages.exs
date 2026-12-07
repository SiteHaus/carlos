defmodule Carlos.Repo.Migrations.AddPlayersAndRecapMessages do
  use Ecto.Migration

  def change do
    # Display names, refreshed whenever someone uses the bot, for compact views like /week.
    create table(:players, primary_key: false) do
      add :user_id, :integer, primary_key: true
      add :name, :string, null: false

      timestamps(type: :utc_datetime)
    end

    # The posted recap, so it can be deleted when the next one replaces it.
    alter table(:recaps) do
      add :channel_id, :integer
      add :message_id, :integer
    end
  end
end
