# Tavs

Party games to play with friends: one person starts a room, everyone else
joins from a phone or laptop with a link or a 4-letter code. No accounts,
no downloads. Play it at [tavs.app](https://tavs.app).

## The games

- **Sketch It** (2–8 players): take turns drawing a secret word while
  everyone else guesses, live. Faster guesses score more, for the guesser
  and the artist.
- **Odd One Out** (3–8): everyone gets the same secret word except one
  player, who only learns the category. One clue each, then a secret
  vote. 49 categories in five packs, and you choose which to play.
- **Most Likely To** (3–8): "Who's most likely to…?" Anonymous votes; the
  most-voted player takes the title.
- **Hangman** (2–8): one player sets a word, everyone else guesses at
  once, each with a balloon that loses air with every miss.
- **In Sync** (2): answer the same questions apart and see how you match.
- **Who Is It?** (2): become someone secret; 20 yes/no questions to work
  out who.
- **Bagh-Chal** (2): the traditional hunt game from Nepal. Four tigers
  against twenty goats.
- **Snakes and Ladders** (2–6): the race to 100, as it began in India as
  Moksha Patam, with ladders for virtues and snakes for vices.

In every room the host can restart or switch the game without anyone
leaving, and everyone can send emoji reactions. A player who drops out
gets their seat back by rejoining with the same name.

## What's in the repo

| Folder | What it is |
|---|---|
| `packages/game_core` | The rules of every game and the messages between players and the server. Plain Dart, runs anywhere. |
| `packages/game_host` | The game server: rooms, players and reconnects over WebSockets. It can also serve the web app. |
| `app` | The Flutter app players use, for the web, Android, iOS and macOS. |

The server is the referee: players send their moves, the server applies
the rules from `game_core` and sends everyone the new state. Rooms live in
memory, so restarting the server ends every game.

## Getting started

You need [Flutter](https://docs.flutter.dev/get-started/install) (stable
channel), which includes Dart.

```sh
git clone https://github.com/gbigyan/tavs.git
cd tavs/app
flutter pub get
```

### Run the tests

From the root of the repo:

```sh
(cd packages/game_core && dart pub get && dart test)
(cd packages/game_host && dart pub get && dart test)
(cd app && flutter test)
```

### Play it on your computer

Build the web app, then start the server. It serves the app and the games
on one address.

```sh
(cd app && flutter build web --wasm --release)
cd packages/game_host
WEB_ROOT=../../app/build/web dart run bin/server.dart
```

Open <http://localhost:8080>, start a game, and open the invite link in a
second browser window to play against yourself. Set `PORT` to use another
port.

### Work on the app

Start the server on its own:

```sh
cd packages/game_host
dart run bin/server.dart
```

and, in another terminal, run the app with hot reload:

```sh
cd app
flutter run -d chrome
```

Debug builds connect to the server on port 8080 of the same machine. To
use another server, pass `--dart-define=TAVS_SERVER=wss://example.com/ws`.

## Playing with friends

- **On the same Wi-Fi:** start the server as in *Play it on your
  computer*, find your computer's local address (for example
  `192.168.1.23`) and have everyone open `http://<that address>:8080`.
- **Anywhere:** put the server behind a tunnel that gives it an `https`
  address, such as `cloudflared tunnel --url http://localhost:8080`, and
  share that address.
- **Offline on a hotspot:** the phone and desktop apps (not the web
  version) can host a room themselves. Tap **Host on this device**; others
  on the same hotspot join with the address and code it shows.

## Deploying

`deploy.sh` builds the web app and deploys it with the server to
[Fly.io](https://fly.io) using `fly.toml` and the `Dockerfile`. To deploy
your own copy, change the app name in `fly.toml` and run `./deploy.sh`.
Keep it to a single machine: rooms live in memory, so a second machine
would not see the first one's rooms.

## Adding a game

1. Write its rules as a `GameRules` class in
   `packages/game_core/lib/src/games/`. Use the `Random` you are given for
   dice and shuffles, and override `viewFor` to hide what a player must not
   see.
2. Register it in the `games` map in `packages/game_core/lib/src/game.dart`.
3. Test it in `packages/game_core/test/`.
4. Add its screen in `app/lib/games/`, show it in `app/lib/screens/room_screen.dart`
   and give it a card in `app/lib/games/catalog.dart`.

## How players talk to the server

JSON messages over a WebSocket at `/ws`.

| Direction | Messages |
|---|---|
| player → server | `create {name, gameId}` · `join {code, name, token?}` · `action {action}` · `leave` · `kick {playerId}` · `switch {gameId}` · `react {emoji}` |
| server → player | `welcome {code, playerId, token, gameId}` · `room {players, state, timerMs?, gameId}` · `relay {from, action}` · `reaction {from, emoji}` · `error {reason}` |

Keep the `token` from `welcome` to take your seat back after a dropped
connection.

## Licence

Tavs is free software under the [GNU Affero General Public License v3.0](LICENSE).
You may use, change and share it. If you run a changed version as a
server that other people use, you must offer them its source code under
the same licence.

The bundled fonts (Fredoka and Nunito, in `app/assets/fonts`) are under the
SIL Open Font License; their licence files sit next to them.
