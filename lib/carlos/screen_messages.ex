defmodule Carlos.ScreenMessages do
  @moduledoc """
  Remembers each user's latest private screen per command (keyed by
  `{user_id, command}`) so rerunning the command can delete the old one.

  Discord only lets a bot delete an ephemeral message through the interaction
  token that produced it, and tokens expire after 15 minutes. Older screens
  can't be cleaned up, so we just skip them.
  """
  use Agent
  require Logger

  @token_ttl_ms :timer.minutes(15) - :timer.seconds(30)

  def start_link(_), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  @doc "Delete the previous screen for this key (if still deletable) and remember the new one."
  def replace(key, interaction) do
    previous = Agent.get_and_update(__MODULE__, &Map.pop(&1, key))
    touch(key, interaction)

    with {app_id, token, at} <- previous,
         true <- System.monotonic_time(:millisecond) - at < @token_ttl_ms do
      case Nostrum.Api.Interaction.delete_response(app_id, token) do
        {:ok} -> :ok
        # Already dismissed by the user, or otherwise gone.
        {:error, err} -> Logger.warning("Old screen not deleted: #{inspect(err)}")
      end
    end
  end

  @doc "Record the newest token that can delete the user's current screen."
  def touch(key, %{application_id: app_id, token: token}) do
    now = System.monotonic_time(:millisecond)
    Agent.update(__MODULE__, &Map.put(&1, key, {app_id, token, now}))
  end
end
