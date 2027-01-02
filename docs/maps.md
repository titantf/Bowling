# Add a map

Bowling runs on every map whose name starts with `bowl_` or `bowling_`. It needs to know where the players and the
pins stand. That is one block per map in `addons/sourcemod/configs/bowling/maps.cfg`. The block of `bowl_alley_rc1` is
there already, so copy it and change the numbers.

## Find the numbers

You need the generic admin flag (`b`), and `bowling_shared 0`: with 1 there are no pins outside a match. Load your map,
then type these in the console.

1. **Pins.** Look at the floor where the pin goes and type `sm_teleport Pin#1`. The pin stands up there. Lane 1 has
   `Pin#1` to `Pin#10`, lane 2 has `Pin#11` to `Pin#20`. The first pin of a lane is the one closest to the player, then
   two, three and four behind it.
2. **Copy them.** `sm_getpos 1` prints the pins of lane 1 as lines for `maps.cfg`, `sm_getpos 2` those of lane 2.
3. **Players.** Stand where the player rolls and type `sm_getpos`: those are the numbers of `lane1_playingpos`. Do the
   same behind the lane, where they go after the turn, for `lane1_exitpos`.
4. **Angles.** Stand between the pins, look at the player and type `sm_getpos` once more. The numbers after "looks at"
   are `lane1_anglepos`, the way the pins face.
5. **Check.** Load the map again and type `sm_bowl_pincheck` (needs the rcon flag, `m`). The server log then says how
   many pins of each lane stand, and that a pin falls when it is hit.

## The file

`x`, `y` and `z` are separate lines. `lane2_` works the same as `lane1_`.

```
"Bowling"
{
	"bowl_alley_rc1"        // the name of the map, without .bsp
	{
		"Players"
		{
			// where the player stands to roll
			"lane1_playingpos_x"	"65.201431"
			"lane1_playingpos_y"	"1791.190551"
			"lane1_playingpos_z"	"2.031250"

			// where they go after the turn
			"lane1_exitpos_x"	"66.068328"
			"lane1_exitpos_y"	"1612.255249"
			"lane1_exitpos_z"	"0.031250"
		}
		"Pins"
		{
			// the way the pins face
			"lane1_anglepos_x"	"-0.346446"
			"lane1_anglepos_y"	"-89.998428"
			"lane1_anglepos_z"	"0.000000"

			// pin 1 of 10
			"lane1_pin1pos_x"	"72.639099"
			"lane1_pin1pos_y"	"2687.895263"
			"lane1_pin1pos_z"	"0.031250"
		}
	}
}
```

Made a map, or the numbers for one? [Send them](https://github.com/titantf/Bowling/issues) and they go into the next
release.
