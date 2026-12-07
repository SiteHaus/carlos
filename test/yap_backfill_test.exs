defmodule Carlos.Yap.BackfillTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap.{Backfill, Store}

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Carlos.Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Carlos.Repo, {:shared, self()})
    :ok
  end

  defp message(id, user, content, bot \\ false) do
    %{
      id: id,
      channel_id: 10,
      author: %{id: user, bot: bot},
      content: content,
      timestamp: ~U[2026-10-29 12:00:00Z]
    }
  end

  # Channel 10 holds ids 1..150. Ids divisible by 3 are user 1's "go titans N",
  # except id 3 is "/yap" and id 6 is a bare link; id 9 is a bot posing as user 1.
  # Everything else is user 2's (100 messages). Channel 11 can't be read.
  defp channel_10 do
    for id <- 150..1//-1 do
      cond do
        id == 3 -> message(id, 1, "/yap")
        id == 6 -> message(id, 1, "https://x.com")
        id == 9 -> message(id, 1, "beep boop", true)
        rem(id, 3) == 0 -> message(id, 1, "go titans #{id}")
        true -> message(id, 2, "user two says #{id}")
      end
    end
  end

  defp fetch(10, before) do
    page = channel_10() |> Enum.filter(&(before == nil or &1.id < before)) |> Enum.take(100)
    {:ok, page}
  end

  defp fetch(11, _before), do: {:error, %{status_code: 403}}

  # A fetch that reports each call to the test process.
  defp counting(test) do
    fn ch, before ->
      send(test, {:fetched, ch, before})
      fetch(ch, before)
    end
  end

  defp run_channel(channel, fetch) do
    case Backfill.step_channel(channel, fetch, fn _ -> :ok end, &public/1) do
      :more -> run_channel(channel, fetch)
      other -> other
    end
  end

  defp fetches do
    receive do
      {:fetched, ch, before} -> [{ch, before} | fetches()]
    after
      0 -> []
    end
  end

  test "pages through a channel keeping only opted-in people's learnable messages" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10, 11])
    assert run_channel(10, &fetch/2) == :idle
    assert run_channel(11, &fetch/2) == :idle
    assert Store.next_progress(1) == nil
    assert Store.count(1) == 47
    assert Store.count(2) == 0
  end

  test "one pass serves everyone queued on a channel" do
    Store.opt_in(1, "sam", 10, 100)
    Store.opt_in(2, "alex", 10, 101)
    Store.start_progress(1, [10])
    Store.start_progress(2, [10])
    assert run_channel(10, counting(self())) == :idle
    assert Store.count(1) == 47
    assert Store.count(2) == 100
    assert fetches() == [{10, nil}, {10, 51}]
  end

  test "a newcomer reads from the top, then shares the scan when it catches up" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])
    assert Backfill.step_channel(10, &fetch/2, fn _ -> :ok end, &public/1) == :more
    assert Store.next_progress(1).before_id == 51

    Store.opt_in(2, "alex", 10, 101)
    Store.start_progress(2, [10])
    assert run_channel(10, counting(self())) == :idle
    # Alex's first page (newest) doesn't move Sam; from 51 down they go together.
    assert fetches() == [{10, nil}, {10, 51}]
    assert Store.next_progress(1) == nil and Store.next_progress(2) == nil
    assert Store.count(1) == 47
    assert Store.count(2) == 100
  end

  test "real human authors (bot: nil) are kept" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])
    human = %{message(1, 1, "go titans go") | author: %Nostrum.Struct.User{id: 1}}

    assert Backfill.step_channel(10, fn _, _ -> {:ok, [human]} end, fn _ -> :ok end, &public/1) ==
             :more

    assert Store.count(1) == 1
  end

  test "transient errors retry the channel; missing access skips it" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])
    flaky = fn _, _ -> {:error, %{status_code: 500}} end
    assert Backfill.step_channel(10, flaky, fn _ -> :ok end, &public/1) == :retry
    assert Store.next_progress(1).channel_id == 10
    denied = fn _, _ -> {:error, %{status_code: 403, response: %{code: 50001}}} end
    assert Backfill.step_channel(10, denied, fn _ -> :ok end, &public/1) == :more
    assert Store.next_progress(1) == nil
  end

  defp public(_channel), do: :public

  test "a channel that turned private is skipped, an unknown one retried" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])
    never = fn _, _ -> flunk("read a channel it shouldn't") end

    assert Backfill.step_channel(10, never, fn _ -> :ok end, fn _ -> :unknown end) == :retry
    assert Store.next_progress(1).channel_id == 10
    assert Backfill.step_channel(10, never, fn _ -> :ok end, fn _ -> :private end) == :more
    assert Store.next_progress(1) == nil
    assert Store.count(1) == 0
  end

  test "a page that arrives after forget-me stores nothing" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])

    late = fn _, _ ->
      Store.forget(1)
      {:ok, [message(1, 1, "go titans go")]}
    end

    Backfill.step_channel(10, late, fn _ -> :ok end, &public/1)
    assert Store.count(1) == 0
  end

  test "learn sees each stored message" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])
    test = self()
    Backfill.step_channel(10, &fetch/2, &send(test, {:learned, &1.id}), &public/1)
    assert_received {:learned, 150}
    refute_received {:learned, 149}
  end

  test "progress survives a restart" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])
    assert Backfill.step_channel(10, &fetch/2, fn _ -> :ok end, &public/1) == :more
    assert Store.next_progress(1).before_id == 51
    assert run_channel(10, &fetch/2) == :idle
    assert Store.count(1) == 47
  end

  test "the worker reads several channels at once and announces each person once" do
    Store.opt_in(1, "sam", 10, 100)
    Store.opt_in(2, "alex", 10, 101)
    test = self()

    gated = fn ch, _before ->
      send(test, {:fetching, ch, self()})

      receive do
        :go ->
          {:ok, [message(ch * 10, 1, "go titans #{ch}"), message(ch * 10 + 1, 2, "hey #{ch}")]}
      end
    end

    start_supervised!(
      {Backfill,
       visibility: fn _ -> :public end,
       fetch: gated,
       channels: fn -> [10, 11, 12] end,
       learn: fn _ -> :ok end,
       announce: fn user, n -> send(test, {:announced, user, n}) end,
       concurrency: 3}
    )

    # All three channels are in flight before any of them answers.
    pids =
      for _ <- 1..3 do
        assert_receive {:fetching, ch, pid}, 1000
        {ch, pid}
      end

    assert pids |> Enum.map(&elem(&1, 0)) |> Enum.sort() == [10, 11, 12]
    for {_, pid} <- pids, do: send(pid, :go)

    assert_receive {:announced, 1, 3}, 1000
    assert_receive {:announced, 2, 3}, 1000
    refute_receive {:announced, _, _}, 100
    assert Store.pending_backfills() == []
    wait_idle()
    stop_supervised!(Backfill)
  end

  test "a failed channel lookup doesn't finish the backfill" do
    Store.opt_in(1, "sam", 10, 100)
    test = self()

    start_supervised!(
      {Backfill,
       visibility: fn _ -> :public end,
       fetch: fn _, _ -> {:ok, []} end,
       channels: fn -> :error end,
       learn: fn _ -> :ok end,
       announce: fn user, n -> send(test, {:announced, user, n}) end,
       retry_ms: 1000}
    )

    refute_receive {:announced, _, _}, 200
    assert Store.pending_backfills() == [1]
    wait_idle()
    stop_supervised!(Backfill)
  end

  test "forget-me mid-backfill stops further pages" do
    Store.opt_in(1, "sam", 10, 100)
    test = self()

    endless = fn ch, before ->
      send(test, {:fetched, ch, before})
      top = before || 1_000_000
      {:ok, for(id <- (top - 1)..(top - 100)//-1, do: message(id, 1, "go titans #{id}"))}
    end

    start_supervised!(
      {Backfill,
       visibility: fn _ -> :public end,
       fetch: endless,
       channels: fn -> [10] end,
       learn: fn _ -> :ok end}
    )

    assert_receive {:fetched, 10, _}, 1000
    Store.forget(1)
    :ok = Backfill.cancel(1)
    # A page already in flight may finish; after that, nothing more is read.
    Process.sleep(100)
    fetches()
    assert Store.count(1) == 0
    refute_receive {:fetched, _, _}, 200
    wait_idle()
    stop_supervised!(Backfill)
  end

  # Wait until no page reads are in flight, so stopping the worker can't
  # kill a task mid-query.
  defp wait_idle(tries \\ 200) do
    if map_size(:sys.get_state(Backfill).running) > 0 and tries > 0 do
      Process.sleep(10)
      wait_idle(tries - 1)
    end
  end
end
