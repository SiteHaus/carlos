defmodule Carlos.Yap.Commands do
  @moduledoc "What /yap and /forget-me answer. `Bot` sends it."

  alias Carlos.{Cooldown, Yap}
  alias Carlos.Yap.{Backfill, Copy, Store}

  @cooldown 30

  @doc """
  A public remix, or a private reason there isn't one. The cooldown is
  checked last, so only a yap that posts uses it up.
  """
  def yap(user_id, person, about, now \\ DateTime.utc_now()) do
    with :ok <- if(Store.any_opted_in?(), do: :ok, else: {:private, Copy.nobody_opted_in()}),
         :ok <- permission(person),
         {:ok, text} <- generate(person, about),
         :ok <- cooldown(user_id, now) do
      {:public, text}
    end
  end

  def forget_me(user_id) do
    if not Store.opted_in?(user_id) and Store.count(user_id) == 0 do
      Copy.nothing_to_forget()
    else
      # Delete first: the backfill may be busy on a slow page, and it skips
      # anyone no longer opted in anyway, so cancelling is just tidy-up.
      Yap.forget(user_id, Store.forget(user_id))
      Backfill.cancel(user_id)
      Copy.forgot()
    end
  end

  defp permission(nil), do: :ok

  defp permission(person) do
    if Store.opted_in?(person), do: :ok, else: {:private, Copy.no_permission(person)}
  end

  defp generate(person, about) do
    case Yap.yap(person || :all, blank_to_nil(about)) do
      {:ok, text} -> {:ok, text}
      {:error, :unknown_seed} -> {:private, Copy.unknown_word(about)}
      {:error, _} -> {:private, Copy.not_enough()}
    end
  end

  defp cooldown(user_id, now) do
    case Cooldown.check({:yap, user_id}, @cooldown, now) do
      :ok -> :ok
      {:wait, _} -> {:private, Copy.cooldown()}
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(about) do
    case String.trim(about) do
      "" -> nil
      word -> word
    end
  end
end
