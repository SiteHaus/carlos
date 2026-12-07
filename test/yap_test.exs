defmodule Carlos.YapTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap
  alias Carlos.Yap.Store

  @at ~U[2026-10-29 12:00:00Z]

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Carlos.Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Carlos.Repo, {:shared, self()})

    Store.opt_in(1, "sam", 10, 100)

    for {id, text} <- [
          {1, "the titans are gonna lose again tonight"},
          {2, "honestly i am gonna get tacos after work"}
        ],
        do: Store.insert(%{id: id, user_id: 1, channel_id: 10, content: text, sent_at: @at})

    start_supervised!(Yap)
    :ok
  end

  defp eventually_ok(fun) do
    Enum.find_value(1..50, fun.(), fn _ ->
      case fun.() do
        {:ok, _} = ok -> ok
        _ -> nil
      end
    end)
  end

  test "boot loads stored messages per person and for everyone" do
    assert {:ok, _} = eventually_ok(fn -> Yap.yap(1, nil) end)
    assert {:ok, _} = eventually_ok(fn -> Yap.yap(:all, nil) end)
    assert Yap.yap(2, nil) == {:error, :empty}
  end

  test "add teaches a new person" do
    Store.opt_in(2, "alex", 10, 101)

    {:ok, row} =
      Store.insert(%{id: 3, user_id: 2, channel_id: 10, content: "go titans go", sent_at: @at})

    Yap.add(row)
    assert Yap.pick_seed(~w(go)) == "go"
    assert Yap.yap(2, "jets") == {:error, :unknown_seed}
  end

  test "forget removes a person from everyone's model" do
    Yap.forget(1, Store.forget(1))
    assert Yap.yap(:all, nil) == {:error, :empty}
    assert Yap.yap(1, nil) == {:error, :empty}
  end

  test "remove(nil) and removing an unknown message are no-ops" do
    assert Yap.remove(nil) == :ok
    assert Yap.remove(%Carlos.YapMessage{id: 999, user_id: 3, content: "never stored"}) == :ok
    assert {:ok, _} = eventually_ok(fn -> Yap.yap(1, nil) end)
  end

  test "remove unlearns one message" do
    Yap.remove(Store.delete_message(2))
    assert Yap.pick_seed(~w(tacos)) == nil
  end

  test "add ignores a row that's no longer stored (forgotten in between)" do
    Store.opt_in(2, "alex", 10, 101)

    {:ok, row} =
      Store.insert(%{id: 4, user_id: 2, channel_id: 10, content: "jets jets jets", sent_at: @at})

    Store.forget(2)
    Yap.add(row)
    assert Yap.pick_seed(~w(jets)) == nil
  end

  test "bulk deletes unlearn every message" do
    Carlos.Yap.Listener.messages_delete([1, 2, 999])
    assert Yap.yap(:all, nil) == {:error, :empty}
    assert Store.all_messages() == []
  end

  test "chime lines start from a known word, else fall back to unseeded" do
    # From "honestly" the walk can switch messages at "gonna"; "tacos" only
    # replays a message tail, which counts as a copy.
    assert {:ok, "honestly" <> _} =
             eventually_ok(fn -> Carlos.Yap.Chime.line("honestly though") end)

    assert {:ok, _} = eventually_ok(fn -> Carlos.Yap.Chime.line("jets jets jets") end)
  end

  # "gonna" is in both messages, "tacos" in one: the rarer word is the topic.
  test "pick_seed prefers the rarest known word" do
    assert Yap.pick_seed(~w(what about gonna tacos)) == "tacos"
    assert Yap.pick_seed(~w(TACOS?)) == "TACOS?"
  end

  test "pick_seed only returns known words" do
    assert Yap.pick_seed(~w(jets tacos)) == "tacos"
    assert Yap.pick_seed(~w(jets)) == nil
    assert Yap.pick_seed([]) == nil
  end
end
