<p align="center"><a href="https://bowl.titan.tf"><img src="https://raw.githubusercontent.com/titantf/Bowling/master/.github/banner.webp" alt="Bowling: ten Medics lined up as pins and a lit Loose Cannon ball" width="100%" /></a></p>

# Bowling

Ten-pin bowling in Team Fortress 2. The pins are Medics, the ball comes out of a Loose Cannon, and the scoring is the
real one. Two lanes, up to six players on each.

**[Download](https://github.com/titantf/Bowling/releases/latest)** · [Trailer](https://www.youtube.com/watch?v=kXK2yqUzSo4) (with an older version of the map) · [Report a bug](https://github.com/titantf/Bowling/issues)

<p>
<img src="screenshots/1.jpg" alt="bowl_alley_rc1: the alley with its lanes" width="49%" />
<img src="screenshots/2.jpg" alt="bowl_alley_rc1: a lane seen from the benches" width="49%" />
</p>

## How to play

1. Join a team and type `!bowl`, then pick a lane.
2. Type `!ready`. The match starts when everybody on the lane is ready, or after two minutes.
3. On your turn you stand on the lane with one ball. Aim at the pins and shoot. You have 10 seconds for each ball.
   Aim a little up, hold fire for a moment and let go: the ball then blows up between the pins, before it touches the floor.
4. After ten frames the best score wins.

| Type | What it does |
|---|---|
| `!bowl`, `!join`, `!lane`, `!lanes` | Pick a lane. `!bowl 1` goes straight to lane 1 |
| `!ready`, `!r` | Say that you are ready |
| `!leave` | Leave the lane |
| `!btop` | The ten best scores of the server |
| `!bscore` | Your own best score, games, strikes and spares |
| `!bhelp` | The rules, in the game |

### Scoring

A frame is two balls.

- **Strike:** all ten pins with the first ball. 10 points, plus the pins of your next two balls.
- **Spare:** all ten pins with both balls. 10 points, plus the pins of your next ball.
- **Frame 10:** a strike or a spare gives you a third ball.
- Twelve strikes in a row are a perfect game: 300.

Not rolling a ball in three turns takes you off the lane. One ball in a turn is enough to stay.

## Install

You need a TF2 server with [SourceMod 1.12](https://www.sourcemod.net/downloads.php) and
[Metamod](https://www.sourcemm.net/downloads.php). Nothing else.

1. Download `bowling.zip` from the [latest release](https://github.com/titantf/Bowling/releases/latest).
2. Unzip it into the `tf` folder of the server. The plugin, the map and the sounds are in it.
3. Set `maxplayers` to 32. The pins take 20 slots, so 12 are left for people, six on each lane.
4. Change the map to `bowl_alley_rc1`.

If people do other things on your server as well, set `bowling_shared 1`. The ten pins of a lane then join when a match
starts and leave when it ends, so they take no slots while nobody bowls. A match needs 14 free slots, and it ends
when fewer than 2 are left for people (`bowling_free_slots`). Everybody keeps their team, bowlers go to BLU, other bots
stay, `sm_bowl_pincheck` needs 24 free slots, and nobody but the player of the turn can hit a pin.

The plugin only does something on maps that start with `bowl_` or `bowling_`. It can stay loaded on a server with other maps.

| File of a release | For |
|---|---|
| `bowling.zip` | A new server: everything |
| `bowling-update.zip` | An update: the plugin, the map settings and the translations, without the map and the sounds |
| `bowling-fastdl.zip` | Your download host (`sv_downloadurl`): the compressed map and sounds |

**Update:** unzip `bowling-update.zip` into the `tf` folder and change the map. It replaces
`addons/sourcemod/configs/bowling/maps.cfg`, so keep a copy if you added a map of your own. What changed is in the
[changelog](CHANGELOG.md).

## Settings

Put them in `cfg/server.cfg`, or in `cfg/sourcemod/bowling.cfg`. The plugin writes that second file at its first start,
with all settings as comments: take the `//` in front of a line away to use it. It then counts more than `server.cfg`.

| Setting | Default | From, to | What it does |
|---|---|---|---|
| `bowling_maxplayers` | 6 | 1, 6 | Most players on one lane |
| `bowling_wfp_time` | 120 | 10, 600 | Seconds a lane waits for more players |
| `bowling_countdown` | 10 | 3, 60 | Seconds from the call for a match to its first turn |
| `bowling_next_time` | 3 | 2, 15 | Seconds from one turn to the next |
| `bowling_roll_time` | 10 | 5, 60 | Seconds to roll each ball |
| `bowling_inactive_strikes` | 3 | 1, 10 | Turns without a ball before a player is taken off the lane |
| `bowling_shared` | 0 | 0, 1 | Pins join only for a match, for a server where people do other things too. Read when the map starts |
| `bowling_free_slots` | 2 | 1, 10 | With `bowling_shared 1`: a match ends when fewer slots than this are free for people. It needs two more than this to start, and ten for its pins |
| `bowling_pin_health` | 125 | 1, 150 | Health of a pin. Lower makes strikes and spares easier: above 90 a ball that touched the floor fells only the pins it hits, 150 is how it was before |
| `bowling_bots` | 0 | 0, 1 | Lets bots play, for testing |

**High scores** need no setup: they go to a file on the server, `addons/sourcemod/data/sqlite/bowling.sq3`. To keep them
in MySQL, or to share them between servers, add an entry named `bowling` to `addons/sourcemod/configs/databases.cfg`.

**Languages:** English, German, Spanish, French, Polish, Portuguese, Russian and Chinese (simplified and traditional).
Every player sees their own. The texts are in
[bowling.phrases.txt](translations/bowling.phrases.txt), and corrections are welcome.

**More maps:** [docs/maps.md](docs/maps.md) shows how to add one.

| Admin command | Flag | What it does |
|---|---|---|
| `sm_teleport <name>` | generic | Puts a player or a pin where you look |
| `sm_getpos [name, 1 or 2]` | generic | Prints a position, or the pins of a lane for `maps.cfg` |
| `sm_bowl_pincheck` | rcon | Puts up the pins of both lanes and logs whether they stand and fall |

## Build it yourself

`spcomp bowling.sp` in the `scripting` folder, with SourceMod 1.12. On GitHub, each change is first
[played by bots on a real server](tests/server.sh), then released.

## Credits

Everybody who helped is in [CONTRIBUTORS.md](CONTRIBUTORS.md).

- **Plugin:** myst and titan.tf
- **Map:** `bowl_alley_rc1` by Sretzo, older versions by Brad
- **License:** [GPL-3.0](LICENSE)

Originally made for [titan.tf](https://titan.tf).
