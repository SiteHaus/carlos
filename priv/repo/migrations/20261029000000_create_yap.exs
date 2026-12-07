defmodule Carlos.Repo.Migrations.CreateYap do
  use Ecto.Migration

  def change do
    # Chat that opted-in players let Carlos learn from (Carlos.Yap).
    create table(:yap_messages, primary_key: false) do
      add :id, :integer, primary_key: true
      add :user_id, :integer, null: false
      add :channel_id, :integer, null: false
      add :content, :string, null: false
      add :sent_at, :utc_datetime, null: false
    end

    create index(:yap_messages, [:user_id])

    # How far each player's history backfill got in each channel.
    create table(:yap_backfill_progress) do
      add :user_id, :integer, null: false
      add :channel_id, :integer, null: false
      add :before_id, :integer
      add :done, :boolean, null: false, default: false
    end

    create unique_index(:yap_backfill_progress, [:user_id, :channel_id])

    alter table(:players) do
      add :yap_opt_in, :boolean, null: false, default: false
      add :yap_backfilled_at, :utc_datetime
      # The opt-in message, so the "Done" line can reply to it.
      add :yap_optin_channel_id, :integer
      add :yap_optin_message_id, :integer
    end
  end
end
