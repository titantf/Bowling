#!/bin/bash
# Plays bowling on a real, empty TF2 server: Metamod, SourceMod and one Bowling zip, nothing else.
#
#   tests/server.sh <bowling.zip>
#
# .github/workflows/server-test.yml runs it on a throwaway GitHub-hosted runner. tests/bowling_test.sp adds four bots
# that bowl on both lanes; this script checks what the plugin logs, the database and the files.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true ]] || { echo "only on a GitHub-hosted runner"; exit 2; }
ZIP=$(realpath "$1")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$RUNNER_TEMP/server-test SRV=$RUNNER_TEMP/server-test/tf2
TF=$SRV/tf SM=$SRV/tf/addons/sourcemod LOG=$RUNNER_TEMP/srcds.log
SM_URL=https://sm.alliedmods.net/smdrop/1.12/sourcemod-1.12.0-git7265-linux.tar.gz
SM_SHA=10e91e2baf0417eb8ee1d2a378f2fc7e4375741fb823773f89f80ce85b277e49
MM_URL=https://mms.alliedmods.net/mmsdrop/2.0/mmsource-2.0.0-git1286-linux.tar.gz
MM_SHA=3813528baf8de57a9ff9417785c788c54ba0d56e10d2a9712a447bee2b53a05a
MAP=bowl_alley_rc1
FAILED=0
say() { echo; echo "=== $*"; }
die() { echo "::error::$*"; tail -n 120 "$LOG" 2>/dev/null || true; logs | tail -n 80 || true; exit 1; }
logs() { cat "$SM"/logs/*.log 2>/dev/null | tr -d '\r'; }
check() { # <what> <regex> [least]
	local n; n=$(logs | grep -cE -- "$2" || true)
	if ((n >= ${3:-1})); then
		echo "ok    $1"; echo "- $1" >>"$RUNNER_TEMP/passed.md"
	else
		echo "::error::$1: found $n times, wanted ${3:-1}: $2"; FAILED=1
	fi
}
fetch() { # <url> <sha256> <file>
	curl -fsSL --retry 5 -o "$3" "$1"
	echo "$2  $3" | sha256sum -c - >/dev/null
}

say "Metamod, SourceMod"
mkdir -p "$W/steamcmd" "$SRV" "$W/sm"
fetch "$SM_URL" $SM_SHA "$W/sm.tgz"
fetch "$MM_URL" $MM_SHA "$W/mm.tgz"
tar -xzf "$W/sm.tgz" -C "$W/sm"

say "compile the test plugin"
"$W/sm/addons/sourcemod/scripting/spcomp64" "$ROOT/tests/bowling_test.sp" -i"$W/sm/addons/sourcemod/scripting/include" -v0 -o"$W/bowling_test.smx"

say "TF2 (app 232250)"
sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /opt/hostedtoolcache/CodeQL &  # room for the game
export DEBIAN_FRONTEND=noninteractive
sudo dpkg --add-architecture i386
sudo apt-get -o DPkg::Lock::Timeout=300 -o Acquire::Retries=3 update -qq
sudo apt-get -o DPkg::Lock::Timeout=300 -o Acquire::Retries=3 install -y -qq lib32gcc-s1 lib32stdc++6 libcurl4-gnutls-dev:i386 \
	libtinfo5:i386 libncurses5:i386 libsdl2-2.0-0:i386 sqlite3 unzip >/dev/null
wait
curl -fsSL --retry 3 https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz | tar -xz -C "$W/steamcmd"
for _ in 1 2 3; do
	"$W/steamcmd/steamcmd.sh" +force_install_dir "$SRV" +login anonymous +app_update 232250 +quit >"$W/steamcmd.log" 2>&1 && [[ -f $TF/steam.inf ]] && break
	sleep 15
done
[[ -f $TF/steam.inf ]] || { tail -n 30 "$W/steamcmd.log"; die "no TF2"; }
mkdir -p ~/.steam/sdk32
ln -sf "$W/steamcmd/linux32/steamclient.so" ~/.steam/sdk32/steamclient.so
grep PatchVersion "$TF/steam.inf"

say "install, as the README says"
tar -xzf "$W/mm.tgz" -C "$TF"
tar -xzf "$W/sm.tgz" -C "$TF"
[[ ! -e $TF/maps/$MAP.bsp ]] || die "the game has $MAP already"
unzip -q "$ZIP" -d "$TF"
unzip -l "$ZIP"
cp "$W/bowling_test.smx" "$SM/plugins/"
printf 'sv_lan 1\nsv_voiceenable 0\nsv_allowupload 0\nhostname bowling test\nmp_timelimit 0\ntf_bot_quota 0\nsv_hibernate_when_empty 0\n' >"$TF/cfg/server.cfg"

say "play"
mkfifo "$W/console"
: >"$LOG"
exec 9<>"$W/console"
cd "$SRV"
# script gives the server a terminal, so its output reaches the log at once
setsid script -qfc "env LD_LIBRARY_PATH=.:bin ./srcds_linux -game tf -console -norestart -insecure -nohltv -port 27015 +ip 127.0.0.1 +sv_lan 1 +sv_voiceenable 0 +sv_allowupload 0 +maxplayers 32 +map $MAP" /dev/null <"$W/console" >"$LOG" 2>&1 &
wait_for() { # <seconds> <regex> [seconds without a new line that mean it is stuck]
	local end=$((SECONDS + $1))
	while ((SECONDS < end)); do
		if logs | grep -qE -- "$2"; then return 0; fi
		if logs | grep -qE 'FAIL|Exception reported'; then echo "stopped early, the log has a mistake"; return 1; fi
		if [[ -n ${3:-} && -z $(find "$SM/logs" -name '*.log' -newermt "-$3 seconds") ]]; then
			echo "stopped early, nothing happened for $3 seconds"; return 1
		fi
		sleep 2
	done
	return 1
}
wait_for 180 'Bowling: added 20 pins' || die "no 20 pins"
SETTINGS=$TF/cfg/sourcemod/bowling.cfg
cat "$SETTINGS" || true
[[ $(grep -cE '^//bowling_[a-z_]+ "[0-9]+"' "$SETTINGS" || true) == 10 ]] || { echo "::error::$SETTINGS does not have the 10 settings"; FAILED=1; }
wait_for 90 '\[test\] ok: 4 bots play|\[test\] FAIL' || die "no bots"
wait_for 60 'match started' || die "no match"
wait_for 600 'lane 1, match ended' 60 || { FAILED=1; echo "::error::the match on lane 1 did not end"; }
wait_for 30 'a score of 300 is in the database' || true
sleep 3

say "a hit pin falls; nothing is left after an unload; the plugin loads again; another map is left alone"
echo sm_bowl_pincheck >&9; sleep 3
# scores of bots go when the plugin starts, a player's score stays
sqlite3 "$SM/data/sqlite/bowling.sq3" "SELECT steamid, name, best, games, strikes, spares FROM bowling_scores;
	INSERT INTO bowling_scores (steamid, name, best, games, total) VALUES ('1', 'player', 123, 1, 123);"
before=$(logs | grep -c 'Bowling: added' || true)
echo bowling_test_unload >&9
wait_for 90 '\[test\] unload: done' || { FAILED=1; echo "::error::the unload test did not end"; }
sleep 8
after=$(logs | grep -c 'Bowling: added' || true)
echo "times pins were added: $before before the unload, $after after the plugin was loaded again"
[[ $after == $((before + 1)) ]] || { echo "::error::no pins after the plugin was loaded in the middle of a map"; FAILED=1; }
echo "sm plugins reload bowling" >&9; sleep 8
echo "sm plugins info bowling" >&9; sleep 2
before=$(logs | grep -c 'Bowling: added' || true)
echo "changelevel ctf_2fort" >&9; sleep 45
after=$(logs | grep -c 'Bowling: added' || true)
echo "changelevel $MAP" >&9; sleep 45
last=$(logs | grep -c 'Bowling: added' || true)
echo "times pins were added: $before before ctf_2fort, $after there, $last after coming back"
[[ $before == "$after" && $last == $((after + 1)) ]] || { echo "::error::pins on the wrong map, or none after a map change"; FAILED=1; }

say "bowling_shared 1: a server where people do other things too"
echo 'bowling_shared 1' >>"$TF/cfg/server.cfg"
echo 'bowling_shared 1' >&9
echo 'bowling_countdown 5' >>"$SETTINGS"
echo "changelevel $MAP" >&9
wait_for 300 '\[test\] shared: done|\[test\] FAIL: shared' || true
sleep 2
echo sm_bowl_pincheck >&9; sleep 4
echo bowling_countdown >&9; sleep 2
echo quit >&9; sleep 3

say "the log"
logs | grep -E 'owling|\[test\]|rror' || true
say "results"
: >"$RUNNER_TEMP/passed.md"
check "20 pins join without sv_cheats" 'Bowling: added 20 pins \(sv_cheats untouched\)' 3
check "both lanes start with ten pins up" 'match started with 2 player\(s\), 10 of 10 pins standing, 20 pins' 2
check "frames 2 to 10 on lane 1" 'lane 1, frame [0-9]+ of 10\.' 9
check "the pins stand up one after the other, no freeze" '\[test\] ok: [12] pins stood up in one frame'
check "the match ends after frame 10" 'lane 1, match ended after 10 of 10 frames, 2 player\(s\), [12] score'
check "all strikes score 300, with three balls in frame 10" 'frame 10, T1 rolled 3 ball\(s\), score 300, inactive: no'
check "one ball in frame 10 is not inactive (#1)" 'frame 10, T2 rolled [123] ball\(s\), score [0-9]+, inactive: no \(0 of 3\)'
check "T2 is never inactive" 'T2 rolled [123] ball\(s\), score [0-9]+, inactive: no' 10
check "somebody who never rolls is inactive for three turns" 'T4 rolled 0 ball\(s\), score 0, inactive: yes' 3
check "a real ball knocks pins down" '\[test\] a real ball of T2 knocked down pin' 5
check "a taunt stops when the turn comes (#2)" 'T3 was taunting when the turn came\. Taunt stopped: yes, holds tf_weapon_cannon'
check "a player dies in his turn" '\[test\] T3 dies with the ball in his hands: yes'
check "the lane goes on after a death in the turn (#4)" 'lane 2, frame 5, T3 rolled 0 ball'
check "the lane opens again when its last player leaves in his turn (#4)" 'lane 2, everybody left in frame 8, the lane is open again'
check "the scores of real games" '\[test\] ok: scoring' 7
check "high scores need no setup (#3)" 'Bowling: high scores are on \(sqlite\), the record is 0\.'
check "a finished game is in the database (#3)" 'Bowling: a score of 300 is in the database\.'
check "a player's score is still there after a restart of the plugin (#3)" 'Bowling: high scores are on \(sqlite\), the record is 123\.'
check "a hit pin falls on both lanes, with bowling_shared too" 'pin check: lane [12] has 10 of 10 pins standing, a hit pin falls: yes' 4
check "nothing is left after an unload in the middle of a turn" '\[test\] ok: unload' 10
check "shared: a new round leaves the pins and the bowler in place" '\[test\] ok: shared, (nine pins and the bowler are back|the bowler has the ball after)' 2
check "shared: the plugin loads without pins" 'Bowling: on, shared with what else people do here\.'
check "shared: ten pins join for a match" 'Bowling: added 10 pins \(sv_cheats untouched\)'
check "shared: one ball at a time, also when a plugin fills the clip" 'lane 1, frame 1, S1 rolled [12] ball\(s\)'
check "shared: teams, damage and slots" '\[test\] ok: shared' 12
check "shared: a match ends when people need its slots" 'lane 1, the match ends, people need the slots of its pins\.'
check "shared: pins leave after a match and after the check" 'Bowling: (10|20) pins left, [0-9]+ of 32 slots are free\.' 2
if logs | grep -E '\[test\] FAIL'; then echo "::error::the test plugin found a mistake"; FAILED=1; fi
if logs | grep -E 'Exception reported|\[bowling\.smx\].*(cannot|could not|no database|only )|\.smx\] .*Unable to load'; then echo "::error::errors in the log"; FAILED=1; fi
if cat "$SM"/logs/errors_*.log 2>/dev/null | tr -d '\r' | grep -vE 'error session started|Error log file session closed|Info \(map |^$'; then echo "::error::SourceMod wrote an error log"; FAILED=1; fi
if ! tr -d '\r' <"$LOG" | grep -qF '"bowling_countdown" = "5"'; then echo "::error::cfg/sourcemod/bowling.cfg is not read"; FAILED=1; fi
sqlite3 -header "$SM/data/sqlite/bowling.sq3" 'SELECT * FROM bowling_scores' || true
if ((FAILED)); then die "bowling test failed"; fi
{ echo "**Bowling works on a clean TF2 $(sed -n 's/^PatchVersion=//p' "$TF/steam.inf" | tr -d '\r') server** ($(basename "$ZIP") on Metamod and SourceMod 1.12)."; echo; cat "$RUNNER_TEMP/passed.md"; } >>"$GITHUB_STEP_SUMMARY"
say "PASSED"
