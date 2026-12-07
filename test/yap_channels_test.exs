defmodule Carlos.Yap.ChannelsTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap
  alias Carlos.Yap.{Channels, Store}

  @guild 1
  @deny_view %{id: 1, deny: 1024}

  defp channel(type, overwrites \\ []), do: %{type: type, permission_overwrites: overwrites}

  test "a channel hiding from @everyone is private" do
    assert Channels.visibility(channel(0, [@deny_view]), nil, @guild) == :private
    assert Channels.visibility(channel(0), nil, @guild) == :public
    assert Channels.visibility(channel(0, [%{id: 99, deny: 1024}]), nil, @guild) == :public
    assert Channels.visibility(channel(0, [%{id: 1, deny: 2048}]), nil, @guild) == :public
    assert Channels.visibility(channel(0, nil), nil, @guild) == :public
  end

  test "threads follow their parent; private threads are private" do
    assert Channels.visibility(channel(11), channel(0), @guild) == :public
    assert Channels.visibility(channel(11), channel(0, [@deny_view]), @guild) == :private
    assert Channels.visibility(channel(12), channel(0), @guild) == :private
    # A thread whose parent we couldn't see is private.
    assert Channels.visibility(channel(11), nil, @guild) == :private
  end

  describe "purge" do
    setup do
      :ok = Ecto.Adapters.SQL.Sandbox.checkout(Carlos.Repo)
      Ecto.Adapters.SQL.Sandbox.mode(Carlos.Repo, {:shared, self()})
      start_supervised!(Yap)
      :ok
    end

    test "purge deletes only definitely-private channels" do
      Store.opt_in(1, "sam", 20, 100)

      for {id, channel} <- [{5, 10}, {6, 20}, {7, 30}] do
        {:ok, row} =
          Store.insert(%{
            id: id,
            user_id: 1,
            channel_id: channel,
            content: "go titans number #{id}",
            sent_at: ~U[2026-10-29 12:00:00Z]
          })

        Yap.add(row)
      end

      lookup = fn
        10 -> :private
        20 -> :public
        30 -> :unknown
      end

      assert [%{id: 5}] = Channels.purge(lookup)
      assert Enum.sort(Store.channel_ids()) == [20, 30]
    end
  end

  test "reset forgets every answer, threads included" do
    Agent.update(Channels, &Map.merge(&1, %{5 => :public, 6 => :public}))
    Channels.reset()
    assert Agent.get(Channels, & &1) == %{}
  end
end
