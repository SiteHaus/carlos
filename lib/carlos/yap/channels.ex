defmodule Carlos.Yap.Channels do
  @moduledoc """
  Which channels Yap may learn from: public ones only. A channel is private
  when its overwrite for @everyone (the role whose id is the guild id) denies
  View Channel. Private threads are private; other threads follow their
  parent. Answers are memoized and dropped when a channel changes.

  When Discord can't be asked, the answer is `:unknown`: not public enough
  to learn from, and not private enough to delete anything over.
  """
  use Agent
  require Logger

  alias Carlos.Yap
  alias Carlos.Yap.Store

  @view_channel 1024
  @threads [10, 11, 12]
  @private_thread 12

  def start_link(_), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  @doc "Pure: `:public` or `:private`. `parent` is the thread's parent channel (nil otherwise)."
  def visibility(%{type: @private_thread}, _parent, _guild_id), do: :private

  def visibility(%{type: type}, parent, guild_id) when type in @threads do
    if parent, do: visibility(parent, nil, guild_id), else: :private
  end

  def visibility(channel, _parent, guild_id) do
    hidden? =
      Enum.any?(channel.permission_overwrites || [], fn o ->
        o.id == guild_id and Bitwise.band(o.deny || 0, @view_channel) != 0
      end)

    if hidden?, do: :private, else: :public
  end

  @doc "True only for channels known to be public."
  def public?(channel_id), do: lookup(channel_id) == :public

  @doc "`:public`, `:private`, or `:unknown` (Discord couldn't be asked; not memoized)."
  def lookup(channel_id) do
    case Agent.get(__MODULE__, &Map.get(&1, channel_id)) do
      nil ->
        answer = fetch(channel_id)
        if answer != :unknown, do: Agent.update(__MODULE__, &Map.put(&1, channel_id, answer))
        answer

      answer ->
        answer
    end
  end

  @doc """
  Forget every memoized answer (some channel's permissions changed). All of
  them, since a thread's answer comes from its parent.
  """
  def reset, do: Agent.update(__MODULE__, fn _ -> %{} end)

  @doc """
  Delete and unlearn stored messages from channels `lookup` says are private.
  Unknown channels are kept. Returns the deleted messages.
  """
  def purge(lookup \\ &lookup/1) do
    for channel_id <- Store.channel_ids(),
        lookup.(channel_id) == :private,
        row <- Store.delete_channel(channel_id) do
      Yap.remove(row)
      row
    end
  end

  defp fetch(channel_id) do
    guild_id = Application.get_env(:carlos, :guild_id)

    with {:ok, channel} <- Nostrum.Api.Channel.get(channel_id),
         {:ok, parent} <- parent(channel) do
      visibility(channel, parent, guild_id)
    else
      error ->
        Logger.warning("Yap: couldn't check channel #{channel_id}: #{inspect(error)}")
        :unknown
    end
  end

  defp parent(%{type: type, parent_id: id}) when type in @threads and id != nil,
    do: Nostrum.Api.Channel.get(id)

  defp parent(_channel), do: {:ok, nil}
end
