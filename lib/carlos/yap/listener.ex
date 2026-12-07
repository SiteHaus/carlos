defmodule Carlos.Yap.Listener do
  @moduledoc """
  What Yap does with chat: the opt-in phrase opts its author in, opted-in
  people's messages are learned, and deletes are unlearned. Everyone else's
  messages are checked for the phrase and dropped, never stored. Nothing is
  learned outside public channels (`Carlos.Yap.Channels`).
  """
  require Logger

  alias Carlos.Yap
  alias Carlos.Yap.{Backfill, Channels, Chime, Clean, Copy, Sheldon, Store}
  alias Nostrum.Api.Message

  @doc """
  Decide what a message means for Yap (pure). Opting in works anywhere;
  learning only in public channels.
  """
  def action(msg, opted_in?, public?) do
    cond do
      not ours?(msg) ->
        :ignore

      Clean.opt_in?(msg.content) ->
        :opt_in

      opted_in? and public? and Clean.learnable?(msg.content) ->
        {:learn, Clean.clean(msg.content)}

      true ->
        :ignore
    end
  end

  def message_create(msg) do
    cond do
      from_sheldon?(msg) -> sheldon_message(msg)
      ours?(msg) -> human_message(msg)
      true -> :ok
    end

    :ok
  end

  defp human_message(msg) do
    opted_in? = Store.opted_in?(msg.author.id)
    # Only ask Discord about the channel when there's something to learn.
    public? = opted_in? and Channels.public?(msg.channel_id)

    case action(msg, opted_in?, public?) do
      :opt_in ->
        opt_in(msg)

      {:learn, text} ->
        learn(msg, text)
        talk_back(msg)

      :ignore ->
        talk_back(msg)
    end
  end

  # Sheldon is never learned from or opted in; Carlos only talks back.
  defp sheldon_message(msg) do
    if addressed?(msg, bot_id()),
      do: Chime.answer_sheldon(msg),
      else: Chime.maybe(msg)
  end

  # Talked to: always answer. Otherwise maybe chime in.
  defp talk_back(msg) do
    if addressed?(msg, bot_id()),
      do: Chime.answer(msg),
      else: Chime.maybe(msg)
  end

  defp bot_id, do: Application.get_env(:carlos, :bot_user_id)

  @doc "The message is from Sheldon (the group's GenAI bot) in our guild."
  def from_sheldon?(msg) do
    sheldon = Sheldon.id()

    sheldon != nil and msg.guild_id != nil and
      msg.guild_id == Application.get_env(:carlos, :guild_id) and
      msg.author.id == sheldon
  end

  @doc "The message @'s Carlos or replies to one of his messages."
  def addressed?(_msg, nil), do: false

  def addressed?(msg, bot_id) do
    mentions = Map.get(msg, :mentions) || []
    replied_to = Map.get(msg, :referenced_message)

    Enum.any?(mentions, &(&1.id == bot_id)) or
      (is_map(replied_to) and is_map(replied_to.author) and replied_to.author.id == bot_id)
  end

  def message_delete(id) do
    Yap.remove(Store.delete_message(id))
    :ok
  end

  # Moderator purges arrive as one event.
  def messages_delete(ids), do: Enum.each(ids, &message_delete/1)

  @doc "Reply to a message without pinging anyone; fine if it's been deleted."
  def reply(channel_id, message_id, content) do
    Message.create(channel_id, reply_options(message_id, content))
  end

  # `:none` is what Nostrum's message API understands (it sends parse: []).
  def reply_options(message_id, content) do
    %{
      content: content,
      message_reference: %{message_id: message_id, fail_if_not_exists: false},
      allowed_mentions: :none
    }
  end

  # ✅, URL-encoded: Nostrum puts the emoji straight into the request path.
  def already_reaction, do: URI.encode_www_form("✅")

  defp ours?(msg) do
    # Discord leaves `bot` out for humans, so it is nil, not false.
    msg.guild_id != nil and msg.guild_id == Application.get_env(:carlos, :guild_id) and
      msg.author.bot != true
  end

  defp opt_in(msg) do
    case Store.opt_in(msg.author.id, name(msg), msg.channel_id, msg.id) do
      :new ->
        Logger.info("Yap: #{msg.author.id} opted in")
        Backfill.enqueue(msg.author.id)
        reply(msg.channel_id, msg.id, Copy.permission_received())

      :already ->
        with {:error, err} <- Message.react(msg.channel_id, msg.id, already_reaction()),
             do: Logger.warning("Yap: couldn't react to the opt-in phrase: #{inspect(err)}")
    end
  end

  defp learn(msg, text) do
    attrs = %{
      id: msg.id,
      user_id: msg.author.id,
      channel_id: msg.channel_id,
      content: text,
      sent_at: sent_at(msg)
    }

    with {:ok, row} <- Store.insert(attrs), do: Yap.add(row)
  end

  @doc false
  def sent_at(%{timestamp: %DateTime{} = t}), do: DateTime.truncate(t, :second)
  def sent_at(_), do: DateTime.utc_now(:second)

  # Server nickname, else Discord display name, else username.
  defp name(msg) do
    member = Map.get(msg, :member)
    (member && member.nick) || msg.author.global_name || msg.author.username
  end
end
