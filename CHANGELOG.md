# Changelog

Older changes are on the [releases page](https://github.com/titantf/Bowling/releases).

## A new round, deaths and unloading

- A new round no longer breaks a match. The game puts everybody at their spawn then, the pins too. They now go back to
  their spots and the player of the turn goes back to the lane, with a full turn if he had not rolled yet.
- A player who dies in his turn loses the rest of that turn, always. Before, he sometimes got his second ball at the spawn.
- The score next to a player's name goes back to 0 when a match is stopped or the plugin is unloaded, not only at the end
  of a match.
- The confetti and other effects also go away when the plugin is unloaded.
- High scores come back at the next map when the database was down at the start.
- A map without its players or its pins in `maps.cfg` is now an error in the log, and nobody can join a lane there. Before,
  players were sent to the middle of the map.
- The pins fade ten times a second, not in every frame: less work for the server.

## Settings

- New: `bowling_countdown`, `bowling_next_time` and `bowling_free_slots`. Their defaults are the numbers from before.
- New file: `cfg/sourcemod/bowling.cfg`, written at the first start with every setting as a comment. Values in
  `server.cfg` work as before.
- The replies to admin commands are in the translations file too, in English for now.
