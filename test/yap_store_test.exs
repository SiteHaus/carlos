defmodule Carlos.Yap.StoreTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap.Store

  @at ~U[2026-10-29 12:00:00Z]

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Carlos.Repo)
  end

  test "opt_in is :new once, then :already; forget resets it" do
    assert Store.opt_in(1, "sam", 10, 100) == :new
    assert Store.opt_in(1, "sam", 10, 101) == :already
    assert Store.opted_in?(1)
    assert Store.any_opted_in?()
    assert Store.pending_backfills() == [1]
    assert Store.optin_message(1) == {10, 100}

    {:ok, _} =
      Store.insert(%{id: 5, user_id: 1, channel_id: 10, content: "go titans", sent_at: @at})

    assert [%{id: 5}] = Store.forget(1)
    refute Store.opted_in?(1)
    refute Store.any_opted_in?()
    assert Store.count(1) == 0
    assert Store.opt_in(1, "sam", 10, 102) == :new
    assert Store.optin_message(1) == {10, 102}
  end

  test "insert refuses people who aren't opted in" do
    m = %{id: 7, user_id: 2, channel_id: 10, content: "hi there", sent_at: @at}
    assert Store.insert(m) == :not_opted_in
    assert Store.all_messages() == []
  end

  test "insert is idempotent by message id" do
    Store.opt_in(1, "sam", 10, 100)
    m = %{id: 7, user_id: 1, channel_id: 10, content: "hi there", sent_at: @at}
    assert {:ok, _} = Store.insert(m)
    assert Store.insert(m) == :exists
    assert Store.count(1) == 1
    assert [%{id: 7, content: "hi there"}] = Store.all_messages()
  end

  test "delete_message returns the row, or nil when unknown" do
    Store.opt_in(1, "sam", 10, 100)
    {:ok, _} = Store.insert(%{id: 8, user_id: 1, channel_id: 10, content: "a b c", sent_at: @at})
    assert %{id: 8} = Store.delete_message(8)
    assert Store.delete_message(8) == nil
  end

  test "progress walks channels and finishes" do
    Store.opt_in(1, "sam", 10, 100)
    refute Store.has_progress?(1)
    :ok = Store.start_progress(1, [10, 11])
    :ok = Store.start_progress(1, [10, 11])
    assert Store.has_progress?(1)
    p = Store.next_progress(1)
    assert p.channel_id == 10 and p.before_id == nil
    Store.advance(p, 500)
    assert Store.next_progress(1).before_id == 500
    Store.finish_channel(Store.next_progress(1))
    assert Store.next_progress(1).channel_id == 11
    Store.finish_channel(Store.next_progress(1))
    assert Store.next_progress(1) == nil
    Store.finish_backfill(1)
    assert Store.pending_backfills() == []
  end

  test "forget clears progress" do
    Store.opt_in(1, "sam", 10, 100)
    Store.start_progress(1, [10])
    Store.forget(1)
    refute Store.has_progress?(1)
  end
end
