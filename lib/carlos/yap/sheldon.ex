defmodule Carlos.Yap.Sheldon do
  @moduledoc """
  Sheldon, the group's GenAI bot. When Sheldon @'s Carlos or replies to him,
  Carlos answers like he would a person. Sheldon ignores bots, so there's no
  back-and-forth today; the round cap is a safety net in case that changes,
  so the two can never flood the channel. Carlos never learns from Sheldon.
  Unset `SHELDON_USER_ID` turns this off.
  """
  use Agent

  def start_link(_), do: Agent.start_link(fn -> %{count: 0, last: nil} end, name: __MODULE__)

  def id, do: Application.get_env(:carlos, :sheldon_user_id)

  @doc """
  One Sheldon message addressed to Carlos (pure). A gap of `reset_seconds`
  since the last one starts a new conversation; within one, Carlos answers
  at most `max` times.
  """
  def next_round(%{count: count, last: last}, now, max, reset_seconds) do
    count =
      if last && DateTime.diff(now, last) >= reset_seconds, do: 0, else: count

    if count < max,
      do: {:answer, %{count: count + 1, last: now}},
      else: {:quiet, %{count: count, last: now}}
  end

  @doc "Whether Carlos answers this Sheldon message, using up a round if so."
  def answer?(now \\ DateTime.utc_now()) do
    max = Application.get_env(:carlos, :sheldon_max_rounds, 4)
    reset = Application.get_env(:carlos, :sheldon_round_reset_minutes, 10) * 60

    Agent.get_and_update(__MODULE__, fn state ->
      {verdict, state} = next_round(state, now, max, reset)
      {verdict == :answer, state}
    end)
  end
end
