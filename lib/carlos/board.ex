defmodule Carlos.Board do
  @moduledoc """
  The public side of the pick'em channel. Each lock-in posts a one-line
  message, and the picks board (one message, or a few once the league
  outgrows Discord's text limit) always sits below the newest one: it's
  deleted and reposted on every lock-in, and edited in place when picks or
  scores change. Calls go through one process so two lock-ins at once can't
  leave two boards behind.
  """
  use GenServer
  require Logger

  alias Carlos.{Picks, Text}

  @components_v2 32768
  # Discord rate limits can stall a call for a while.
  @timeout :timer.seconds(60)

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Announce a lock-in, then move the board below it."
  def lock_in(submission, week),
    do: GenServer.call(__MODULE__, {:lock_in, submission, week}, @timeout)

  @doc "Re-render the board in place (someone edited picks after locking in)."
  def refresh(week), do: GenServer.call(__MODULE__, {:refresh, week}, @timeout)

  @doc """
  Poller hook: re-render the board so live scores stay current, and
  post a board for a week that has lock-ins but none yet (e.g. after an upgrade).
  """
  def sync(week), do: GenServer.call(__MODULE__, {:sync, week}, @timeout)

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call({:lock_in, submission, week}, _from, state) do
    with {:ok, msg} <- post(Text.locked_in(submission.user_id, week)) do
      Picks.put_announcement(submission, msg.channel_id, msg.id)
    end

    repost(week)
    {:reply, :ok, state}
  end

  def handle_call({:refresh, week}, _from, state) do
    if Picks.board(week) != [], do: edit(week)
    {:reply, :ok, state}
  end

  def handle_call({:sync, week}, _from, state) do
    cond do
      Picks.recapped?(week) or Picks.submitted_users(week) == [] -> :ok
      Picks.board(week) == [] -> upgrade(week)
      true -> edit(week)
    end

    {:reply, :ok, state}
  end

  # Lock-ins from before the board existed were full cards listing every pick;
  # shrink them to one-liners now that the board shows the picks.
  defp upgrade(week) do
    for submission <- submissions_with_messages(week) do
      Nostrum.Api.Message.edit(submission.announce_channel_id, submission.announce_message_id, %{
        flags: @components_v2,
        components: Text.locked_in(submission.user_id, week),
        allowed_mentions: :none
      })
    end

    repost(week)
  end

  defp submissions_with_messages(week) do
    for user_id <- Picks.submitted_users(week),
        submission = Picks.submission(user_id, week),
        submission.announce_message_id != nil,
        do: submission
  end

  defp repost(week) do
    for {channel, msg} <- Picks.board(week), do: delete(channel, msg)

    posted =
      for components <- render(week), {:ok, msg} <- [post(components)] do
        {msg.channel_id, msg.id}
      end

    Picks.put_board(week, posted)
  end

  # Edit in place, unless the board grew or shrank a message (or was deleted
  # by hand), in which case post it fresh.
  defp edit(week) do
    old = Picks.board(week)
    cards = render(week)

    results =
      if length(old) == length(cards) do
        for {{channel, msg}, components} <- Enum.zip(old, cards) do
          Nostrum.Api.Message.edit(channel, msg, %{
            flags: @components_v2,
            components: components,
            allowed_mentions: :none
          })
        end
      else
        [{:error, :resized}]
      end

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil ->
        :ok

      {:error, err} ->
        Logger.info("Reposting picks board after edit failed: #{inspect(err)}")
        repost(week)
    end
  end

  defp render(week) do
    Text.board_cards(week, names(week))
  end

  defp post(components) do
    channel = Application.fetch_env!(:carlos, :recap_channel_id)
    message = %{flags: @components_v2, components: components, allowed_mentions: :none}

    case Nostrum.Api.Message.create(channel, message) do
      {:ok, msg} ->
        {:ok, msg}

      {:error, err} ->
        Logger.error("Posting to the channel failed: #{inspect(err)}")
        :error
    end
  end

  defp delete(channel, msg) do
    case Nostrum.Api.Message.delete(channel, msg) do
      {:ok} -> :ok
      {:error, %{status_code: 404}} -> :ok
      {:error, err} -> Logger.warning("Couldn't delete #{msg}: #{inspect(err)}")
    end
  end

  @doc """
  Display names for everyone who picked this week. Anyone the bot hasn't seen
  yet (e.g. picked before names were tracked) is looked up once and remembered.
  """
  def names(week) do
    user_ids =
      week |> Picks.week_picks() |> Map.values() |> List.flatten() |> Enum.map(&elem(&1, 0))

    known = Picks.player_names(user_ids)

    for id <- Enum.uniq(user_ids),
        not Map.has_key?(known, id),
        name = lookup_name(id),
        into: known do
      Picks.remember_player(id, name)
      {id, name}
    end
  end

  defp lookup_name(user_id) do
    guild_id = Application.fetch_env!(:carlos, :guild_id)

    with {:ok, member} <- Nostrum.Api.Guild.member(guild_id, user_id),
         nil <- member.nick,
         {:ok, user} <- Nostrum.Api.User.get(user_id) do
      user.global_name || user.username
    else
      nick when is_binary(nick) -> nick
      _ -> nil
    end
  end
end
