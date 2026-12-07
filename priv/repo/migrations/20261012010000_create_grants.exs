defmodule Carlos.Repo.Migrations.CreateGrants do
  use Ecto.Migration

  def change do
    # GRMP handed out by hand: refunds, testing money. Counted in every balance.
    create table(:grants) do
      add :user_id, :integer, null: false
      add :amount, :integer, null: false
      add :reason, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:grants, [:user_id])
  end
end
