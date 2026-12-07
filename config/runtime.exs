import Config

# Load KEY=value lines from .env (if present) without overriding real env vars.
env_file = Path.expand("../.env", __DIR__)

if File.exists?(env_file) do
  for line <- File.read!(env_file) |> String.split(~r/\R/),
      line = String.trim(line),
      line != "" and not String.starts_with?(line, "#"),
      [key, value] <- [String.split(line, "=", parts: 2)],
      System.get_env(String.trim(key)) == nil do
    System.put_env(String.trim(key), value |> String.trim() |> String.trim("\""))
  end
end

if config_env() != :test do
  config :nostrum, token: System.fetch_env!("DISCORD_TOKEN")

  config :carlos,
    guild_id: System.fetch_env!("GUILD_ID") |> String.to_integer(),
    recap_channel_id: System.fetch_env!("RECAP_CHANNEL_ID") |> String.to_integer(),
    # Dev escape hatch: lets you test picking after the week has locked.
    allow_late_picks: System.get_env("ALLOW_LATE_PICKS") in ~w(1 true)

  # Where Carlos chimes in on his own. Unset turns chime-ins off.
  general_channel_id =
    case System.get_env("GENERAL_CHANNEL_ID") do
      id when id in [nil, ""] -> nil
      id -> String.to_integer(id)
    end

  config :carlos,
    general_channel_id: general_channel_id,
    yap_chime_channels: if(general_channel_id, do: [general_channel_id], else: [])

  # Sheldon, the group's GenAI bot. Unset turns the Sheldon bit off.
  config :carlos,
    sheldon_user_id:
      (case System.get_env("SHELDON_USER_ID") do
         id when id in [nil, ""] -> nil
         id -> String.to_integer(id)
       end)

  if path = System.get_env("DATABASE_PATH") do
    config :carlos, Carlos.Repo, database: path
  end
end
