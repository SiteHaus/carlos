defmodule Carlos.Poller do
  @moduledoc """
  Every few minutes: pull scores from ESPN, then post a recap for any week
  that just finished, or a leaderboard when games go final mid-week. Because it works from DB state, it catches up after downtime.
  """
  use GenServer
  require Logger

  alias Carlos.{Board, ESPN, Picks, Text}

  @interval :timer.minutes(10)
  @components_v2 32768

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Run a sync right now (handy from iex)."
  def sync_now, do: send(__MODULE__, :sync_now)

  @impl true
  def init(nil) do
    send(self(), :tick)
    {:ok, nil}
  end

  @impl true
  def handle_info(:tick, state) do
    run()
    Process.send_after(self(), :tick, @interval)
    {:noreply, state}
  end

  # Off-schedule run that doesn't start a second timer chain.
  def handle_info(:sync_now, state) do
    run()
    {:noreply, state}
  end

  # Each step is guarded so one bad payload can't crash the poller over and
  # over (enough crashes in a row would take the whole app down).
  defp run do
    safely("ESPN sync", &sync/0)
    safely("recaps", &post_recaps/0)

    if week = Picks.current_week() do
      safely("leaderboard", fn -> post_leaderboard(week) end)
      safely("board", fn -> Board.sync(week) end)
    end
  end

  @doc false
  def safely(label, fun) do
    fun.()
    :ok
  rescue
    e ->
      Logger.error("Poller: #{label} failed: " <> Exception.format(:error, e, __STACKTRACE__))
      :error
  catch
    :exit, reason ->
      Logger.error("Poller: #{label} failed: exit #{inspect(reason)}")
      :error
  end

  # When games go final mid-week, post a fresh leaderboard and delete the old
  # one, so the channel holds one at most. Games finishing between syncs share
  # a post. The last game gets the recap instead.
  defp post_leaderboard(week) do
    games = Picks.games(week)
    finals = for g <- games, g.winner != nil, do: g
    seen = Picks.leaderboard_finals(week)
    finished = Enum.reject(finals, &(&1.id in seen))

    if finished != [] and length(finals) < length(games) and not Picks.recapped?(week) and
         Picks.submitted_users(week) != [] do
      channel = Application.fetch_env!(:carlos, :recap_channel_id)
      card = Text.leaderboard_card(week, finished, Board.names(week))
      old = Picks.leaderboard(week)

      message = %{flags: @components_v2, components: card, allowed_mentions: :none}

      case Nostrum.Api.Message.create(channel, message) do
        {:ok, msg} ->
          if old && old.message_id, do: delete(old.channel_id, old.message_id)
          Picks.put_leaderboard(week, msg.channel_id, msg.id, Enum.map(finals, & &1.id))

        {:error, err} ->
          Logger.error("Leaderboard post failed: #{inspect(err)}")
      end
    end
  end

  defp sync do
    with {:ok, games} <- ESPN.fetch() do
      Picks.upsert_games(games)
      # Doubles as a heartbeat: if the bot dies, the log shows roughly when.
      Logger.info("ESPN sync ok (#{length(games)} games)")

      if next = Picks.next_week_to_open() do
        with {:ok, [_ | _] = games} <- ESPN.fetch(next) do
          Picks.upsert_games(games)
          Logger.info("Opened #{inspect(next)} early (#{length(games)} games)")
        end
      end

      # Finish grading older weeks if ESPN moved on before their last game went final.
      for week <- Picks.stale_weeks(Picks.current_week()),
          {:ok, games} <- [ESPN.fetch(week)],
          do: Picks.upsert_games(games)
    else
      {:error, reason} -> Logger.warning("ESPN sync failed: #{inspect(reason)}")
    end
  end

  defp post_recaps do
    channel = Application.fetch_env!(:carlos, :recap_channel_id)

    for week <- Picks.weeks_needing_recap() do
      case Text.recap_card(week) do
        # Nobody picked that week (e.g. the week already underway when the bot first started).
        nil ->
          Picks.mark_recapped(week)

        card ->
          message = %{flags: @components_v2, components: card, allowed_mentions: :none}

          case Nostrum.Api.Message.create(channel, message) do
            {:ok, msg} ->
              # Marked first: if cleanup fails, the recap still never posts twice.
              Picks.mark_recapped(week, msg.channel_id, msg.id)
              clear_channel(week, {msg.channel_id, msg.id})

            {:error, err} ->
              Logger.error("Recap post failed: #{inspect(err)}")
          end
      end
    end
  end

  # The new recap replaces the week's lock-in lines, its picks board and the
  # previous recap, so the channel only ever holds the latest recap plus the
  # current week's lock-ins and board.
  defp clear_channel(week, {new_channel, new_id} = new_recap) do
    for {channel_id, message_id} <- Picks.obsolete_messages(week),
        {channel_id, message_id} != new_recap,
        do: delete(channel_id, message_id)

    Picks.forget_messages(week)
    Picks.put_recap_message(week, new_channel, new_id)
  end

  defp delete(channel_id, message_id) do
    case Nostrum.Api.Message.delete(channel_id, message_id) do
      {:ok} -> :ok
      # Already deleted by hand
      {:error, %{status_code: 404}} -> :ok
      {:error, err} -> Logger.warning("Couldn't delete #{message_id}: #{inspect(err)}")
    end
  end
end
