# Carlos

Carlos is a Discord bot for running an NFL pick'em league with your friends. Everyone
picks a winner for every game each week, and all picks lock at the week's first kickoff. Scores come from ESPN's public scoreboard, and a recap is
posted automatically once every game in the week is final.

- `/picks`: this week's games on one screen (only you see it), one dropdown per game. Submit to announce them; you can still edit until the week locks. Only submitted picks count. Rerunning it clears your previous screen.
- `/week`: the week's picks, game by game, with live and final scores. Until the week locks it shows only your own picks; after that, everyone who submitted.
- `/standings`: season standings. You get 1 point for each week you win (most correct picks; a tie gives everyone tied a point), and total W-L breaks ties.
- `/unlock player:` (Manage Server only): lets one player who missed the lock pick the week's games that haven't kicked off yet.
- Yap: Carlos talks like the group, remixing chat with a Markov chain (no AI). Say "hello carlos i give you permission to look at my message history" in any channel to opt in; Carlos then learns from your new messages and reads back through your old ones, in public channels only (channels hidden from @everyone are skipped, and anything learned there is deleted). Nobody else's messages are stored, and bots are never learned from. `/yap` posts a remix from everyone who opted in, `/yap person:` in one person's style, `/yap about:` starting with a word (30 second cooldown). Remixes that copy a real message too closely, or just replay chat word for word, are thrown out. He also chimes in on his own in the general channel (`GENERAL_CHANNEL_ID`; about 1 in 15 messages, at most once per 5 minutes). `/forget-me` deletes everything he learned from you and stops collecting.
- Sheldon: if your server has another chat bot (ours is an AI bot called Sheldon), put its user ID in `SHELDON_USER_ID` and Carlos answers when it @'s him or replies to him, like he would a person (blank turns it off). Sheldon ignores bots, so it stays one reply; if that ever changes, Carlos stops after 4 replies per conversation (a conversation ends after 10 quiet minutes). He never learns from Sheldon, and every other bot is still ignored.

Pick'em command replies are private, so the pick'em channel only holds a one-line message
per lock-in, the week's picks board, a leaderboard while games go final, and the latest
recap. The board shows everyone who has locked in, game by game (matchup and kickoff, then
who picked each side), and splits into a few messages if it outgrows Discord's 4000
character limit. It moves to the bottom whenever someone locks in, updates when someone
edits, and keeps live scores once the week locks. Each recap deletes that week's lock-ins,
board and leaderboard, and the previous recap.

## Setup

1. Go to https://discord.com/developers/applications, create an app, then open **Bot** and copy its token.
   On the same page, turn on **Message Content Intent** under Privileged Gateway Intents (Yap reads chat).
2. Under **OAuth2 → URL Generator**, tick the `bot` and `applications.commands` scopes and the
   **Send Messages** permission, then open the URL to invite the bot to your server.
3. `cp .env.example .env` and fill it in. Turn on Discord Developer Mode to copy server and channel IDs.
4. `mix deps.get`, then `iex -S mix`.

The SQLite database (`carlos_dev.db`) and its tables are created on first boot.
From iex, `Carlos.Poller.sync_now()` forces an ESPN refresh.

## Running on a Windows PC

`scripts\run.ps1` runs the bot hidden, restarts it 10 seconds after any crash, and logs to
`logs\carlos.log`. To start it at logon, point a scheduled task named "Carlos bot" at it.

- Stop: `powershell -File scripts\stop.ps1`
- Start: `Start-ScheduledTask -TaskName 'Carlos bot'`
- After changing code: stop, then start (it recompiles on start)

The PC has to stay on, awake and logged in.

## Deploying

`MIX_ENV=prod mix release`, copy `_build/prod/rel/carlos` to the server, set the env vars
(plus `DATABASE_PATH` pointing somewhere persistent), and run `bin/carlos start`.
Build on a machine with the same OS/CPU as the server, or build on the server itself.
Run it under something that restarts it if it crashes (systemd on Linux, for example):
Carlos exits when something fatal goes wrong rather than sitting there dead.

Only one copy of Carlos should run per bot token. Two copies answer every command twice and
fight over the database, so stop the old one before starting a new one, and use your own
test bot and server for development.

## Tests

`mix test` (it creates and migrates its own `carlos_test.db`; Discord is never contacted).

## Old tables

Some migrations create tables and columns for features that were removed (a shop, item
trading, moneyline payouts, weekly DMs). They're kept on purpose: deleting or editing old
migrations would break existing databases. Leave them alone; add a new migration instead.

## License

MIT. See `LICENSE`.
