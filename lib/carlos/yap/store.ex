defmodule Carlos.Yap.Store do
  @moduledoc """
  Yap's rows: who opted in, the messages Carlos learned from, and how far
  each person's history backfill got per channel.
  """
  import Ecto.Query

  alias Carlos.{Player, Repo, YapBackfillProgress, YapMessage}

  @doc """
  Opt a player in (creating them if they've never used Carlos). `:already`
  if they were opted in, otherwise `:new`, remembering the opt-in message so
  the backfill's "Done" line can reply to it.
  """
  def opt_in(user_id, name, channel_id, message_id) do
    if opted_in?(user_id) do
      :already
    else
      now = DateTime.utc_now(:second)

      fields = [
        yap_opt_in: true,
        yap_backfilled_at: nil,
        yap_optin_channel_id: channel_id,
        yap_optin_message_id: message_id,
        updated_at: now
      ]

      Repo.insert!(
        struct(Player, [user_id: user_id, name: name, inserted_at: now] ++ fields),
        on_conflict: [set: fields],
        conflict_target: :user_id
      )

      :new
    end
  end

  def opted_in?(user_id) do
    Repo.exists?(from p in Player, where: p.user_id == ^user_id and p.yap_opt_in)
  end

  def any_opted_in?, do: Repo.exists?(from p in Player, where: p.yap_opt_in)

  @doc """
  Store a message, but only while its author is opted in. One statement, so
  a /forget-me can't slip in between the check and the insert. The backfill
  and the live listener can both see a message; the second is `:exists`.
  """
  def insert(attrs) do
    attrs = %{attrs | sent_at: DateTime.truncate(attrs.sent_at, :second)}

    %{num_rows: inserted} =
      Repo.query!(
        """
        INSERT INTO yap_messages (id, user_id, channel_id, content, sent_at)
        SELECT ?1, ?2, ?3, ?4, ?5
        WHERE EXISTS (SELECT 1 FROM players WHERE user_id = ?2 AND yap_opt_in)
        ON CONFLICT (id) DO NOTHING
        """,
        [
          attrs.id,
          attrs.user_id,
          attrs.channel_id,
          attrs.content,
          DateTime.to_iso8601(attrs.sent_at)
        ]
      )

    cond do
      # Not read back: a /forget-me may already have deleted it.
      inserted == 1 -> {:ok, struct(YapMessage, attrs)}
      opted_in?(attrs.user_id) -> :exists
      true -> :not_opted_in
    end
  end

  def stored?(id), do: Repo.exists?(from m in YapMessage, where: m.id == ^id)

  def delete_message(id) do
    case Repo.get(YapMessage, id) do
      nil -> nil
      row -> Repo.delete!(row)
    end
  end

  def all_messages, do: Repo.all(YapMessage)

  @doc "Every channel Yap has stored messages from."
  def channel_ids,
    do: Repo.all(from m in YapMessage, distinct: true, select: m.channel_id)

  @doc "Delete every stored message from one channel. Returns the deleted messages."
  def delete_channel(channel_id) do
    {_, rows} =
      Repo.delete_all(from(m in YapMessage, where: m.channel_id == ^channel_id, select: m))

    rows
  end

  def count(user_id),
    do: Repo.aggregate(from(m in YapMessage, where: m.user_id == ^user_id), :count)

  @doc "Opt a player out and delete everything Yap has of theirs. Returns the deleted messages."
  def forget(user_id) do
    # Opt out first: from then on `insert/1` refuses them, so nothing lands
    # between the delete and the opt-out.
    {:ok, messages} =
      Repo.transaction(fn ->
        Repo.update_all(from(p in Player, where: p.user_id == ^user_id),
          set: [yap_opt_in: false, yap_backfilled_at: nil]
        )

        messages = Repo.all(from m in YapMessage, where: m.user_id == ^user_id)
        Repo.delete_all(from m in YapMessage, where: m.user_id == ^user_id)
        Repo.delete_all(from p in YapBackfillProgress, where: p.user_id == ^user_id)
        messages
      end)

    messages
  end

  def pending_backfills do
    Repo.all(
      from p in Player,
        where: p.yap_opt_in and is_nil(p.yap_backfilled_at),
        select: p.user_id,
        order_by: p.updated_at
    )
  end

  def start_progress(user_id, channel_ids) do
    rows = for c <- channel_ids, do: %{user_id: user_id, channel_id: c, done: false}
    Repo.insert_all(YapBackfillProgress, rows, on_conflict: :nothing)
    :ok
  end

  @doc "Channels someone opted in still needs read."
  def active_channels do
    Repo.all(
      from p in YapBackfillProgress,
        join: pl in Player,
        on: pl.user_id == p.user_id,
        where: not p.done and pl.yap_opt_in,
        distinct: true,
        select: p.channel_id
    )
  end

  @doc "Unfinished progress rows on a channel, for people still opted in."
  def channel_progress(channel_id) do
    Repo.all(
      from p in YapBackfillProgress,
        join: pl in Player,
        on: pl.user_id == p.user_id,
        where: p.channel_id == ^channel_id and not p.done and pl.yap_opt_in
    )
  end

  @doc "Every channel found for them has been read."
  def backfill_done?(user_id) do
    has_progress?(user_id) and next_progress(user_id) == nil
  end

  def has_progress?(user_id) do
    Repo.exists?(from p in YapBackfillProgress, where: p.user_id == ^user_id)
  end

  def next_progress(user_id) do
    Repo.one(
      from p in YapBackfillProgress,
        where: p.user_id == ^user_id and not p.done,
        order_by: p.id,
        limit: 1
    )
  end

  # By id, not by struct: /forget-me can delete the row while a page is in
  # flight, and then there's simply nothing to update.
  def advance(progress, before_id) do
    Repo.update_all(from(p in YapBackfillProgress, where: p.id == ^progress.id),
      set: [before_id: before_id]
    )
  end

  def finish_channel(progress) do
    Repo.update_all(from(p in YapBackfillProgress, where: p.id == ^progress.id),
      set: [done: true]
    )
  end

  def finish_backfill(user_id) do
    Repo.update_all(from(p in Player, where: p.user_id == ^user_id),
      set: [yap_backfilled_at: DateTime.utc_now(:second)]
    )

    :ok
  end

  def optin_message(user_id) do
    case Repo.get(Player, user_id) do
      %{yap_optin_channel_id: c, yap_optin_message_id: m} when is_integer(c) -> {c, m}
      _ -> nil
    end
  end
end
