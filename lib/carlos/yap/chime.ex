defmodule Carlos.Yap.Chime do
  @moduledoc """
  Carlos talking back. He always answers when @'d or replied to, and now and
  then chimes in on his own in the general channel (at most once per gap per
  channel). Either way the yap starts from the message's most distinctive
  word he knows, so it reads like it's about what was said.
  """
  require Logger

  alias Carlos.{Cooldown, Yap}
  alias Carlos.Yap.{Clean, Listener, Sheldon}

  @doc """
  Whether to chime in on a message in `channel_id`. The gap is only checked
  (and started) on a winning roll, so losing rolls don't use it up.
  """
  def roll?(channel_id, now \\ DateTime.utc_now(), rand \\ &:rand.uniform/0) do
    chance = Application.get_env(:carlos, :yap_chime_chance, 0)
    gap = Application.get_env(:carlos, :yap_chime_gap_minutes, 5) * 60

    channel_id in Application.get_env(:carlos, :yap_chime_channels, []) and
      rand.() < chance and
      Cooldown.check({:chime, channel_id}, gap, now) == :ok
  end

  @doc "A yap answering `content`: from its rarest word he knows, else from scratch."
  def line(content) do
    seed = content |> Clean.clean() |> String.split() |> Yap.pick_seed()

    case seed && Yap.yap(:all, seed) do
      {:ok, text} -> {:ok, text}
      _ -> Yap.yap(:all, nil)
    end
  end

  # Just enough to stop someone spamming him; a conversation never waits.
  @answer_cooldown 1

  @doc "Whether Carlos can answer this person again (once per second)."
  def answer_allowed?(user_id, now \\ DateTime.utc_now()) do
    Cooldown.check({:answer, user_id}, @answer_cooldown, now) == :ok
  end

  @doc """
  Answer someone who @'d Carlos or replied to him. The cooldown is only used
  up when there's something to say; with nothing to say he stays quiet. A
  skipped answer is logged, so a quiet Carlos can be explained.
  """
  def answer(msg) do
    with {:ok, text} <- line(msg.content),
         true <- answer_allowed?(msg.author.id),
         {:ok, _} <- Listener.reply(msg.channel_id, msg.id, text) do
      :ok
    else
      false -> Logger.info("Yap: skipped answering #{msg.author.id} (cooldown)")
      {:error, err} -> Logger.warning("Yap: couldn't answer #{msg.author.id}: #{inspect(err)}")
    end

    :ok
  end

  @doc """
  Answer Sheldon when he replies to or @'s Carlos: a normal reply, a few
  rounds per conversation at most (see `Sheldon.next_round/4`), which stands
  in for the per-person cooldown.
  """
  def answer_sheldon(msg) do
    with true <- Sheldon.answer?(),
         {:ok, text} <- line(msg.content),
         {:ok, _} <- Listener.reply(msg.channel_id, msg.id, text) do
      :ok
    else
      false -> Logger.info("Yap: quiet for Sheldon (round cap)")
      {:error, err} -> Logger.warning("Yap: couldn't answer Sheldon: #{inspect(err)}")
    end

    :ok
  end

  def maybe(msg) do
    if roll?(msg.channel_id) do
      with {:ok, text} <- line(msg.content), do: Listener.reply(msg.channel_id, msg.id, text)
    end

    :ok
  end
end
