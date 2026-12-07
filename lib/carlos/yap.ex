defmodule Carlos.Yap do
  @moduledoc """
  Carlos talks like the group. Holds a yap model for everyone who opted in
  plus one per person, built from the stored messages on boot and updated
  as messages come and go (nothing rebuilds per request).
  """
  use GenServer

  alias Carlos.Yap.{Model, Store}

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def add(message), do: GenServer.call(__MODULE__, {:add, message})

  def remove(nil), do: :ok
  def remove(message), do: GenServer.call(__MODULE__, {:remove, message})

  @doc "Unlearn everything of a person's, given their deleted messages."
  def forget(user_id, messages), do: GenServer.call(__MODULE__, {:forget, user_id, messages})

  @doc "A remix from everyone (`:all`) or one person, optionally starting with `seed`."
  def yap(scope, seed), do: GenServer.call(__MODULE__, {:yap, scope, seed})

  @doc """
  The word from `words` to answer about: the rarest one everyone's model
  knows ("titans" over "what"), or nil if it knows none of them.
  """
  def pick_seed(words), do: GenServer.call(__MODULE__, {:pick_seed, words})

  @impl true
  def init(nil) do
    order = Application.get_env(:carlos, :yap_order, 2)
    state = %{order: order, all: Model.new(order), users: %{}}
    {:ok, Enum.reduce(Store.all_messages(), state, &learn/2)}
  end

  @impl true
  # Only learn rows still in the database: a /forget-me between the insert
  # and this call has already deleted it (and forget goes through here too).
  def handle_call({:add, message}, _from, state) do
    {:reply, :ok, if(Store.stored?(message.id), do: learn(message, state), else: state)}
  end

  def handle_call({:remove, message}, _from, state), do: {:reply, :ok, unlearn(message, state)}

  def handle_call({:forget, user_id, messages}, _from, state) do
    state = Enum.reduce(messages, state, &unlearn/2)
    {:reply, :ok, %{state | users: Map.delete(state.users, user_id)}}
  end

  def handle_call({:yap, scope, seed}, _from, state) do
    model = if scope == :all, do: state.all, else: state.users[scope]
    {:reply, if(model, do: Model.yap(model, seed), else: {:error, :empty}), state}
  end

  def handle_call({:pick_seed, words}, _from, state) do
    seed =
      words
      |> Enum.filter(&Model.knows?(state.all, &1))
      |> Enum.min_by(&Model.frequency(state.all, &1), fn -> nil end)

    {:reply, seed, state}
  end

  defp learn(m, state) do
    user = Map.get(state.users, m.user_id, Model.new(state.order))

    %{
      state
      | all: Model.add(state.all, m.id, m.content),
        users: Map.put(state.users, m.user_id, Model.add(user, m.id, m.content))
    }
  end

  defp unlearn(m, state) do
    users =
      case state.users[m.user_id] do
        nil ->
          state.users

        model ->
          model = Model.remove(model, m.id, m.content)

          if Model.empty?(model),
            do: Map.delete(state.users, m.user_id),
            else: Map.put(state.users, m.user_id, model)
      end

    %{state | all: Model.remove(state.all, m.id, m.content), users: users}
  end
end
