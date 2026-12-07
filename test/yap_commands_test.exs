defmodule Carlos.Yap.CommandsTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap
  alias Carlos.Yap.{Backfill, Commands, Copy, Store}

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Carlos.Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Carlos.Repo, {:shared, self()})
    start_supervised!(Yap)

    start_supervised!(
      {Backfill,
       visibility: fn _ -> :public end,
       fetch: fn _, _ -> {:ok, []} end,
       channels: fn -> [] end,
       learn: fn _ -> :ok end,
       announce: fn _, _ -> :ok end}
    )

    :ok
  end

  defp add(user, text) do
    id = System.unique_integer([:positive])

    {:ok, row} =
      Store.insert(%{
        id: id,
        user_id: user,
        channel_id: 10,
        content: text,
        sent_at: ~U[2026-10-29 12:00:00Z]
      })

    Yap.add(row)
  end

  defp eventually_public(fun) do
    Enum.find_value(1..50, fun.(), fn _ ->
      case fun.() do
        {:public, _} = ok -> ok
        _ -> nil
      end
    end)
  end

  test "nobody opted in" do
    assert Commands.yap(1, nil, nil) == {:private, Copy.nobody_opted_in()}
  end

  test "person who hasn't opted in" do
    Store.opt_in(1, "sam", 10, 100)
    assert Commands.yap(1, 2, nil) == {:private, "<@2> hasn't given permission."}
  end

  test "unknown word and not enough data" do
    Store.opt_in(1, "sam", 10, 100)
    add(1, "the titans are gonna lose again tonight")
    assert Commands.yap(1, nil, "jets") == {:private, ~s(No messages mention "jets" yet.)}
    assert Commands.yap(1, nil, nil) == {:private, Copy.not_enough()}
  end

  test "opted in but nothing learned yet" do
    Store.opt_in(1, "sam", 10, 100)
    assert Commands.yap(1, 1, nil) == {:private, Copy.not_enough()}
  end

  test "cooldown applies only after a successful yap" do
    user = System.unique_integer([:positive])
    Store.opt_in(user, "sam", 10, 100)
    add(user, "the titans are gonna lose again tonight")
    add(user, "honestly i am gonna get tacos after work")
    t = ~U[2026-10-29 20:00:00Z]
    assert {:private, _} = Commands.yap(user, nil, "jets", t)
    assert {:public, _} = eventually_public(fn -> Commands.yap(user, nil, nil, t) end)
    assert Commands.yap(user, nil, nil, DateTime.add(t, 10)) == {:private, Copy.cooldown()}
  end

  test "forget_me deletes right away even while the backfill is stuck on a slow page" do
    wait_idle()
    stop_supervised!(Backfill)
    Store.opt_in(1, "sam", 10, 100)
    add(1, "go titans go")
    test = self()

    stuck = fn _, _ ->
      send(test, {:fetching, self()})

      receive do
        :release -> {:ok, []}
      end
    end

    start_supervised!(
      {Backfill,
       visibility: fn _ -> :public end,
       fetch: stuck,
       channels: fn -> [10] end,
       learn: fn _ -> :ok end,
       announce: fn _, _ -> :ok end}
    )

    assert_receive {:fetching, page}, 1000
    task = Task.async(fn -> Commands.forget_me(1) end)
    assert Task.await(task, 1000) == Copy.forgot()
    assert Store.count(1) == 0
    # Let it finish the page and go idle before stopping it mid-query.
    send(page, :release)
    wait_idle()
    stop_supervised!(Backfill)
  end

  test "forget_me" do
    assert Commands.forget_me(9) == Copy.nothing_to_forget()
    Store.opt_in(1, "sam", 10, 100)
    add(1, "go titans go")
    assert Commands.forget_me(1) == Copy.forgot()
    assert Store.count(1) == 0
    refute Store.opted_in?(1)
    assert Yap.yap(1, nil) == {:error, :empty}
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
