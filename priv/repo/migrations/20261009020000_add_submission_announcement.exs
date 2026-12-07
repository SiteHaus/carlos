defmodule Carlos.Repo.Migrations.AddSubmissionAnnouncement do
  use Ecto.Migration

  def change do
    alter table(:submissions) do
      # The public "locked in" message, edited when picks change after submitting.
      add :announce_channel_id, :integer
      add :announce_message_id, :integer
    end
  end
end
