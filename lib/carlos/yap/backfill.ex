defmodule Carlos.Yap.Backfill do
  @moduledoc """
  Reads opted-in people's old messages. Discord has no per-user history, so
  each text channel and active thread is paged back 100 messages at a time.

  One read of a channel serves everyone still waiting on it: each person has
  a cursor per channel (how far back they've been covered), the read starts
  at the newest cursor, and every cursor the page covers moves with it. A
  newcomer reads from the top alone until they reach the others, then they
  share. Several channels are read at once (Discord rate-limits per channel),
  each page in its own task. Progress is saved per channel, so a restart
  resumes where it left off.
  """
  use GenServer
  require Logger

  alias Carlos.Yap
  alias Carlos.Yap.{Channels, Clean, Copy, Listener, Store}

  @page 100
  # Text and announcement channels.
  @text_types [0, 5]
  # A failed page or channel lookup is retried after this long.
  @retry_ms :timer.seconds(30)

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  # Casts: opting in or out never waits on the worker.
  def enqueue(user_id), do: GenServer.cast(__MODULE__, {:enqueue, user_id})

  @doc """
  Drop a person from the queue. Reads only cover people still opted in, and
  the store refuses their messages, so nothing lands after /forget-me.
  """
  def cancel(user_id), do: GenServer.cast(__MODULE__, {:cancel, user_id})

  @doc """
  Read one page of a channel for everyone still waiting on it. `fetch`
  returns a newest-first page before the given id (the latest page for nil);
  `learn` gets each newly stored message. A short page (or missing access)
  finishes the channel for all of them; any other error is `:retry`.
  `:idle` when nobody needs the channel.

  `visibility` (`Carlos.Yap.Channels.lookup/1`) is asked first, since a
  channel can turn private mid-backfill: private finishes it unread,
  unknown retries later.
  """
  def step_channel(channel_id, fetch, learn, visibility) do
    case Store.channel_progress(channel_id) do
      [] ->
        :idle

      rows ->
        case visibility.(channel_id) do
          :public -> read_page(channel_id, rows, fetch, learn)
          :unknown -> :retry
          :private -> finish_rows(rows)
        end
    end
  end

  defp read_page(channel_id, rows, fetch, learn) do
    cursor = if Enum.any?(rows, &is_nil(&1.before_id)), do: nil, else: max_cursor(rows)

    case fetch.(channel_id, cursor) do
      {:ok, messages} ->
        for m <- messages,
            m.author.bot != true and Clean.learnable?(m.content),
            {:ok, row} <- [Store.insert(row(m))],
            do: learn.(row)

        if length(messages) < @page do
          Enum.each(rows, &Store.finish_channel/1)
        else
          oldest = messages |> Enum.map(& &1.id) |> Enum.min()
          # The page covers everything from the cursor down to `oldest`.
          for r <- rows,
              r.before_id == nil or r.before_id > oldest,
              do: Store.advance(r, oldest)
        end

        :more

      # Channels Carlos can't read (or that are gone) are skipped.
      {:error, %{status_code: status}} when status in [403, 404] ->
        finish_rows(rows)

      {:error, _} ->
        :retry
    end
  end

  defp finish_rows(rows) do
    Enum.each(rows, &Store.finish_channel/1)
    :more
  end

  defp max_cursor(rows), do: rows |> Enum.map(& &1.before_id) |> Enum.max()

  defp row(m) do
    %{
      id: m.id,
      user_id: m.author.id,
      channel_id: m.channel_id,
      content: Clean.clean(m.content),
      sent_at: Listener.sent_at(m)
    }
  end

  @impl true
  def init(opts) do
    state = %{
      queue: Store.pending_backfills(),
      running: %{},
      cooling: MapSet.new(),
      scheduled: false,
      pages: 0,
      fetch: Keyword.get(opts, :fetch, &fetch/2),
      visibility: Keyword.get(opts, :visibility, &Channels.lookup/1),
      channels: Keyword.get(opts, :channels, &channels/0),
      learn: Keyword.get(opts, :learn, &Yap.add/1),
      announce: Keyword.get(opts, :announce, &announce/2),
      retry_ms: Keyword.get(opts, :retry_ms, @retry_ms),
      concurrency:
        Keyword.get(
          opts,
          :concurrency,
          Application.get_env(:carlos, :yap_backfill_concurrency, 4)
        )
    }

    :timer.send_interval(:timer.minutes(1), :report)
    {:ok, schedule(state)}
  end

  @impl true
  def handle_cast({:enqueue, user_id}, state) do
    queue = if user_id in state.queue, do: state.queue, else: state.queue ++ [user_id]
    {:noreply, schedule(%{state | queue: queue})}
  end

  def handle_cast({:cancel, user_id}, state) do
    {:noreply, %{state | queue: List.delete(state.queue, user_id)}}
  end

  @impl true
  def handle_info(:work, state) do
    state = %{state | scheduled: false} |> settle_people() |> start_reads()
    {:noreply, state}
  end

  # A page finished.
  def handle_info({ref, result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {channel, running} = pop_ref(state.running, ref)
    state = %{state | running: running, pages: state.pages + 1}
    state = if result == :retry, do: cool(state, channel), else: state
    {:noreply, schedule(state)}
  end

  # A page's task crashed: try that channel again later.
  def handle_info({:DOWN, ref, :process, _pid, reason}, state) do
    {channel, running} = pop_ref(state.running, ref)
    Logger.warning("Yap: backfill read of #{channel} crashed: #{inspect(reason)}")
    {:noreply, schedule(cool(%{state | running: running}, channel))}
  end

  def handle_info({:warm, channel}, state) do
    {:noreply, schedule(%{state | cooling: MapSet.delete(state.cooling, channel)})}
  end

  def handle_info(:wake, state), do: {:noreply, schedule(state)}

  def handle_info(:report, state) do
    if state.pages > 0,
      do: Logger.info("Yap: backfill read #{state.pages} pages in the last minute")

    {:noreply, %{state | pages: 0}}
  end

  # Find channels for newcomers; announce and drop whoever is finished.
  defp settle_people(state) do
    queue =
      Enum.filter(state.queue, fn user ->
        cond do
          not Store.opted_in?(user) -> false
          not Store.has_progress?(user) -> discover(user, state)
          Store.backfill_done?(user) -> finish(user, state)
          true -> true
        end
      end)

    %{state | queue: queue}
  end

  # True to keep waiting on them; false once they're finished (no channels).
  defp discover(user, state) do
    case state.channels.() do
      [] ->
        finish(user, state)

      channels when is_list(channels) ->
        Logger.info("Yap: backfill started for #{user} (#{length(channels)} channels)")
        Store.start_progress(user, channels)
        true

      # Discord couldn't list them: try again later rather than finish empty.
      _ ->
        Process.send_after(self(), :wake, state.retry_ms)
        true
    end
  end

  defp finish(user, state) do
    Store.finish_backfill(user)
    count = Store.count(user)
    Logger.info("Yap: backfill done for #{user} (#{count} messages)")
    state.announce.(user, count)
    false
  end

  defp start_reads(state) do
    busy = Map.values(state.running)

    Store.active_channels()
    |> Enum.reject(&(&1 in busy or MapSet.member?(state.cooling, &1)))
    |> Enum.take(max(state.concurrency - map_size(state.running), 0))
    |> Enum.reduce(state, fn channel, acc ->
      %{ref: ref} =
        Task.async(fn -> step_channel(channel, acc.fetch, acc.learn, acc.visibility) end)

      %{acc | running: Map.put(acc.running, ref, channel)}
    end)
  end

  defp cool(state, nil), do: state

  defp cool(state, channel) do
    Process.send_after(self(), {:warm, channel}, state.retry_ms)
    %{state | cooling: MapSet.put(state.cooling, channel)}
  end

  defp pop_ref(running, ref), do: {running[ref], Map.delete(running, ref)}

  defp schedule(%{scheduled: true} = state), do: state

  defp schedule(state) do
    send(self(), :work)
    %{state | scheduled: true}
  end

  defp fetch(channel_id, before) do
    locator = if before, do: {:before, before}, else: {}
    Nostrum.Api.Channel.messages(channel_id, @page, locator)
  end

  defp channels do
    guild_id = Application.fetch_env!(:carlos, :guild_id)

    with {:ok, channels} <- Nostrum.Api.Guild.channels(guild_id),
         {:ok, %{threads: threads}} <- Nostrum.Api.Thread.list(guild_id) do
      by_id = Map.new(channels, &{&1.id, &1})
      public? = fn c -> Channels.visibility(c, by_id[c.parent_id], guild_id) == :public end

      # Public channels only (see Carlos.Yap.Channels); a thread follows its parent.
      for(c <- channels, c.type in @text_types, public?.(c), do: c.id) ++
        for t <- threads, public?.(t), do: t.id
    else
      _ -> :error
    end
  end

  defp announce(user_id, count) do
    with {channel_id, message_id} <- Store.optin_message(user_id) do
      text = if count == 0, do: Copy.backfill_empty(), else: Copy.backfill_done(count)
      Listener.reply(channel_id, message_id, text)
    end
  end
end
