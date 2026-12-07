defmodule Carlos.Cooldown do
  @moduledoc """
  In-memory cooldowns (e.g. /yap once per 30 seconds per person). A restart
  forgets them, which is fine for anti-spam.
  """
  use Agent

  def start_link(_), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  @doc """
  `:ok` (and starts the window) if `key` hasn't been used in the last
  `seconds`; otherwise `{:wait, ready_at}`.
  """
  def check(key, seconds, now \\ DateTime.utc_now()) do
    Agent.get_and_update(__MODULE__, fn uses ->
      ready_at = uses[key] && DateTime.add(uses[key], seconds)

      if ready_at && DateTime.compare(now, ready_at) == :lt,
        do: {{:wait, ready_at}, uses},
        else: {:ok, Map.put(uses, key, now)}
    end)
  end
end
