defmodule Carlos.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        Carlos.Repo,
        # Runs pending migrations on boot, so a fresh server just works.
        {Ecto.Migrator, repos: [Carlos.Repo]},
        Carlos.Cooldown,
        Carlos.Yap.Sheldon,
        Carlos.Yap.Channels
      ] ++ discord_children()

    Supervisor.start_link(children, strategy: :one_for_one, name: Carlos.Supervisor)
  end

  # Tests run without Discord or ESPN.
  if Mix.env() == :test do
    defp discord_children, do: []
  else
    defp discord_children do
      [
        Carlos.ScreenMessages,
        Carlos.Board,
        Carlos.Poller,
        Carlos.Yap,
        Carlos.Yap.Backfill,
        Carlos.Bot
      ]
    end
  end
end
