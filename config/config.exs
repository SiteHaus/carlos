import Config

config :carlos, ecto_repos: [Carlos.Repo]

# ESPN game ids the league skips entirely. 401872980 is 2026 Week 5 TB @ DAL,
# played before the bot existed, so Week 5 starts with Sunday's games.
config :carlos, excluded_games: ["401872980"]

config :carlos, Carlos.Repo, database: Path.expand("../carlos_#{config_env()}.db", __DIR__)

# Yap: Markov chain order (1..3), and Carlos chiming in on his own in the
# general channel: 1 in 15 messages, at most once per 5 minutes.
config :carlos,
  yap_order: 2,
  yap_chime_chance: 1 / 15,
  yap_chime_gap_minutes: 5,
  yap_chime_channels: [],
  # How many channels the history backfill reads at once.
  yap_backfill_concurrency: 4

# Sheldon (the group's GenAI bot; id from SHELDON_USER_ID): Carlos answers
# him up to 4 times per conversation (one ends after 10 quiet minutes).
config :carlos,
  sheldon_max_rounds: 4,
  sheldon_round_reset_minutes: 10

# Interactions arrive regardless of intents. Yap reads chat, which needs
# message events and Message Content (turned on in the developer portal).
config :nostrum,
  gateway_intents: [:guilds, :guild_messages, :message_content],
  ffmpeg: nil,
  youtubedl: nil,
  streamlink: nil

# Hide per-query SQL and gateway debug chatter.
config :logger, level: :info

if config_env() == :test do
  config :carlos, Carlos.Repo, pool: Ecto.Adapters.SQL.Sandbox
  config :logger, level: :warning
end
