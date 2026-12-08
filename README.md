# Carlos

A Discord bot for running an NFL pick'em league with your friends. Pick a winner for
every game each week; picks lock at the first kickoff, scores come from ESPN, and Carlos
posts a recap when the week is final.

## Commands

- `/picks`: make and submit your picks (only submitted picks count).
- `/week`: the week's picks and live scores. Before the lock you only see your own.
- `/standings`: 1 point per week won (most correct picks), W-L breaks ties.
- `/unlock player:` (Manage Server): let someone who missed the lock pick the games left.
- `/yap`, `/yap person:`, `/yap about:`: Carlos remixes the group's chat (Markov chain, no AI).
- `/forget-me`: delete everything Yap learned from you.

**Yap is opt-in.** Say "hello carlos i give you permission to look at my message history"
to let Carlos learn from your messages in public channels. Nobody else's messages are stored.

## Setup

1. Create an app at https://discord.com/developers/applications, copy the bot token, and
   turn on **Message Content Intent**.
2. Invite it with the `bot` and `applications.commands` scopes and **Send Messages**.
3. `cp .env.example .env` and fill it in.
4. `mix deps.get`, then `iex -S mix`. The SQLite database is created on first boot.

Run one copy per bot token; use your own test bot and server for development.

## Running

- **Windows:** `scripts\run.ps1` keeps it running and logs to `logs\carlos.log`;
  `scripts\stop.ps1` stops it.
- **A server:** `MIX_ENV=prod mix release`, set the env vars plus `DATABASE_PATH`, and run
  `bin/carlos start` under something that restarts it (like systemd).

## Contributing

`mix test` runs the suite (no Discord needed). See `AGENTS.md` for how the code is laid out
and `docs/` for how Carlos is run.
Some old migrations create tables for removed features; leave them alone and add new
migrations instead.

## License

MIT
