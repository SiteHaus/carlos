defmodule Carlos.AppEmojis do
  @moduledoc """
  The bot's own application emojis (team logos). They work in
  any server without needing emoji slots there. The app id comes from READY.
  """
  require Logger

  @api "https://discord.com/api/v10"

  def put_app_id(app_id), do: :persistent_term.put({__MODULE__, :app_id}, app_id)
  def app_id, do: :persistent_term.get({__MODULE__, :app_id}, nil)

  def list do
    case Req.get(@api <> "/applications/#{app_id()}/emojis", headers: auth()) do
      {:ok, %{status: 200, body: %{"items" => items}}} ->
        items

      other ->
        Logger.warning("Couldn't list app emojis: #{inspect(other)}")
        []
    end
  end

  @doc "Download a PNG from `url` and upload it as emoji `name`. Returns the id or nil."
  def create(name, url) do
    case Req.get(url, decode_body: false) do
      {:ok, %{status: 200, body: png}} ->
        upload(name, png)

      other ->
        Logger.warning("Couldn't download emoji #{name}: #{inspect(other)}")
        nil
    end
  end

  # Upload PNG bytes as emoji `name`. Returns the id or nil.
  defp upload(name, bytes) do
    case Req.post(@api <> "/applications/#{app_id()}/emojis",
           headers: auth(),
           json: %{name: name, image: "data:image/png;base64," <> Base.encode64(bytes)}
         ) do
      {:ok, %{status: 201, body: %{"id" => id}}} ->
        String.to_integer(id)

      other ->
        Logger.warning("Couldn't upload emoji #{name}: #{inspect(other)}")
        nil
    end
  end

  defp auth, do: [authorization: "Bot " <> Application.fetch_env!(:nostrum, :token)]
end
