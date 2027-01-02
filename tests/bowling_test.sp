/**
 * Plays bowling with bots and checks the plugin. Only for tests/server.sh, never for a real server.
 *
 *   Lane 1   T1 knocks everything down with every ball: 300 points, three balls in frame 10.
 *            T2 rolls one real ball in each turn and waits, in frame 10 too: never inactive.
 *   Lane 2   T3 taunts whenever he has no ball, dies during the turn of frame 5 and leaves in frame 8.
 *            T4 never rolls: off the lane after three turns.
 *
 * bowling_test_unload then unloads the plugin while T1 has the ball, looks for what is left, and loads it again.
 *
 * With bowling_shared 1 (the last map of the test) other bots play instead, see "Shared" below.
 *
 * tests/server.sh reads the results from the plugin's own log lines, and the "[test]" lines of this file.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <tf2>
#include <tf2_stocks>

#include "../scripting/bowling/state.sp"
#include "../scripting/bowling/scoring.sp"

#define TESTERS 4

int g_iTester[TESTERS + 1];
int g_iTurn[TESTERS + 1];          // turns that began
int g_iShots[TESTERS + 1];         // balls in this turn
int g_iHold[TESTERS + 1];          // frames the attack key is down
bool g_bHadBall[TESTERS + 1];
float g_fNoBall[TESTERS + 1];
int g_iFell;                       // pins that T2's real balls knocked down
int g_iEmptyHands;
int g_iAsked;
int g_iPinsUp;                     // pins that stood up in this frame
int g_iMostPinsUp;
float g_fSpawns;                   // when the first of them did
bool g_bAllAtOnce;                 // sm_bowl_pincheck and the game's own round start put all pins up at once
int g_iShared[3];                  // S1 and S2
float g_fRound;                    // when the last round started
int g_iUnloadWait;

bool IsPin(int client)             // state.sp asks
{
	char name[16];
	return IsClientInGame(client) && GetClientName(client, name, sizeof(name)) && StrContains(name, "Pin#") == 0;
}

public void OnPluginStart()
{
	Test_Scoring();
	HookEvent("player_death", Event_Death);
	HookEvent("player_spawn", Event_Spawn);
	HookEvent("teamplay_round_start", Event_RoundStart);
	AddCommandListener(Listener_PinCheck, "sm_bowl_pincheck");
	RegServerCmd("bowling_test_unload", Command_Unload);
}

public void OnMapStart()
{
	char map[64];
	GetCurrentMap(map, sizeof(map));
	if (StrContains(map, "bowl_") == 0)
	{
		if (FindConVar("bowling_shared").BoolValue)
		{
			CreateTimer(8.0, Timer_SharedBots, _, TIMER_FLAG_NO_MAPCHANGE);
			return;
		}
		CreateTimer(8.0, Timer_AddBots, _, TIMER_FLAG_NO_MAPCHANGE);
	}
}

/** Pins that stand up in one frame: ten at once are a freeze (titantf/titan#5375). Two lanes may do one each. */
public void Event_Spawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client != 0 && IsPin(client) && GetClientTeam(client) == 2 && g_iPinsUp++ == 0)
	{
		g_fSpawns = GetEngineTime();
	}
}

public void OnGameFrame()
{
	if (g_iPinsUp > g_iMostPinsUp && !g_bAllAtOnce)
	{
		g_iMostPinsUp = g_iPinsUp;
		LogMessage("[test] %s: %i pins stood up in one frame, %.1f ms from the first to the end of the ticks",
			g_iPinsUp <= LANES ? "ok" : "FAIL", g_iPinsUp, (GetEngineTime() - g_fSpawns) * 1000.0);
	}
	g_iPinsUp = 0;
	g_bAllAtOnce = false;
}

/** The game spawns everybody when a round starts, also when its wait for players is over: not the lane's doing. */
public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_bAllAtOnce = true;
	g_fRound = GetGameTime();
	LogMessage("[test] the game starts a round, %i pins stood up with it", g_iPinsUp);
}

public Action Listener_PinCheck(int client, const char[] command, int args)
{
	g_bAllAtOnce = true;
	return Plugin_Continue;
}

// Scoring -----------------------------------------------------------------------------------------------------------

/** Plays the balls through the rules of the frames, as lanes.sp does, and compares the score. */
static void Game(const char[] what, const int[] pins, int count, int expected)
{
	Bowler_Clear(0);
	int next;
	bool newRack;
	for (int frame = 1; frame <= FRAMES; frame++)
	{
		int balls, down;
		bool bonus, another = true;
		while (another && next < count)
		{
			int fell = pins[next++];
			balls++;
			down += fell;
			Score_Add(0, fell);
			another = Score_AnotherBall(frame, balls, down == PINS, bonus, newRack);
			if (newRack)
			{
				bonus = true;
				down = 0;
			}
		}
	}
	int score = Score_Of(0);
	LogMessage("[test] %s: scoring, %s: %i of %i, balls %i of %i", score == expected && next == count ? "ok" : "FAIL", what,
		score, expected, next, count);
}

void Test_Scoring()
{
	int strikes[12] = { 10, ... };
	Game("all strikes", strikes, 12, 300);
	int spares[21] = { 5, ... };
	Game("all spares of 5", spares, 21, 150);
	int nines[20];
	for (int i = 0; i < 20; i += 2)
	{
		nines[i] = 9;
	}
	Game("nine and a miss", nines, 20, 90);
	int mixed[] = { 10, 7, 3, 9, 0, 10, 0, 8, 8, 2, 0, 6, 10, 10, 10, 8, 1 };
	Game("mixed, two bonus balls", mixed, sizeof(mixed), 167);
	int last[] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 10 };
	Game("spare on the second ball of frame 10", last, sizeof(last), 20);
	int open[] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 3, 4 };
	Game("strike, 3 and 4 in frame 10", open, sizeof(open), 17);
	int none[20];
	Game("nothing", none, 20, 0);
}

// Players -----------------------------------------------------------------------------------------------------------

public Action Timer_AddBots(Handle timer)
{
	FindConVar("bowling_bots").SetInt(1);
	FindConVar("bowling_roll_time").SetFloat(6.0);
	FindConVar("bowling_wfp_time").SetFloat(30.0);
	for (int i = 1; i <= TESTERS; i++)
	{
		ServerCommand("tf_bot_add 1 demoman blue easy T%i noquota", i);
	}
	CreateTimer(1.0, Timer_Join, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
	return Plugin_Stop;
}

static int Tester(int client)
{
	for (int i = 1; i <= TESTERS; i++)
	{
		if (g_iTester[i] == client)
		{
			return i;
		}
	}
	return 0;
}

public Action Timer_Join(Handle timer)
{
	int found;
	char name[16], wanted[4];
	for (int i = 1; i <= TESTERS; i++)
	{
		FormatEx(wanted, sizeof(wanted), "T%i", i);
		for (int client = 1; client <= MaxClients; client++)
		{
			if (IsClientInGame(client) && GetClientName(client, name, sizeof(name)) && StrEqual(name, wanted) && IsPlayerAlive(client))
			{
				g_iTester[i] = client;
				found++;
			}
		}
	}
	if (found < TESTERS)
	{
		if (++g_iAsked == 30)
		{
			LogMessage("[test] FAIL: only %i of %i bots play", found, TESTERS);
			LogMessage("[test] done");
		}
		return Plugin_Continue;
	}
	LogMessage("[test] ok: %i bots play", found);
	for (int i = 1; i <= TESTERS; i++)
	{
		FakeClientCommand(g_iTester[i], "sm_bowl %i", i <= 2 ? 1 : 2);
	}
	for (int i = 1; i <= TESTERS; i++)
	{
		FakeClientCommand(g_iTester[i], "sm_ready");
	}
	CreateTimer(0.5, Timer_Watch, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
	return Plugin_Stop;
}

/** The Loose Cannon the plugin gives, or -1. */
static int Ball(int client)
{
	int weapon = GetPlayerWeaponSlot(client, 0);
	return weapon != -1 && GetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex") == 996 ? weapon : -1;
}

public Action Timer_Watch(Handle timer)
{
	for (int i = 1; i <= TESTERS; i++)
	{
		int client = g_iTester[i];
		if (client == 0 || !IsClientInGame(client) || !IsPlayerAlive(client))
		{
			continue;
		}
		bool ball = Ball(client) != -1;
		if (ball && !g_bHadBall[i])
		{
			g_iTurn[i]++;
			g_iShots[i] = 0;
			g_iHold[i] = 0;
			if (i == 3 && g_iTurn[i] == 8)
			{
				LogMessage("[test] T3 leaves the server in his turn. Taunts gave him empty hands %i time(s).", g_iEmptyHands);
				KickClient(client);
				g_iTester[i] = 0;
			}
		}
		else if (!ball && g_bHadBall[i])
		{
			g_fNoBall[i] = GetGameTime();
		}
		g_bHadBall[i] = ball;

		if (i == 3 && ball && g_iTurn[i] == 5)
		{
			// Damage, because the game sometimes ignores a forced suicide.
			SetEntProp(client, Prop_Data, "m_takedamage", 2);
			SDKHooks_TakeDamage(client, 0, 0, 5000.0, DMG_GENERIC);
			LogMessage("[test] T3 dies with the ball in his hands: %s", IsPlayerAlive(client) ? "not yet" : "yes");
			continue;
		}
		if (i == 3 && !ball)
		{
			if (g_fNoBall[i] != 0.0 && GetGameTime() - g_fNoBall[i] > 0.4 && GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") == -1)
			{
				g_iEmptyHands++;
				LogMessage("[test] FAIL: T3 holds nothing after his turn");
			}
			if (!TF2_IsPlayerInCondition(client, TFCond_Taunting))
			{
				FakeClientCommand(client, "taunt");
			}
		}
	}
	return Plugin_Continue;
}

/** The testers stand still; T1, T2 and T3 shoot straight at the pins when they have a ball. */
public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	if (client == g_iShared[1])
	{
		return Shared_Shoot(client, buttons, impulse, vel, angles, weapon);
	}
	int i = Tester(client);
	if (i == 0)
	{
		return Plugin_Continue;
	}
	buttons = 0;
	impulse = 0;
	weapon = 0;
	vel = { 0.0, 0.0, 0.0 };

	int cannon = Ball(client);
	bool shoots = i != 4 && !(i == 2 && g_iShots[i] >= 1) && !(i == 3 && g_iTurn[i] == 5);
	if (cannon == -1 || !shoots || g_iTurn[i] == 0 || !g_bHadBall[i])
	{
		return Plugin_Changed;
	}
	angles[0] = float(g_iTurn[i] % 5);
	angles[1] = 90.0;
	angles[2] = 0.0;
	TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
	if (GetEntProp(cannon, Prop_Send, "m_iClip1") > 0)
	{
		// The cannon shoots when the key goes up.
		g_iHold[i]++;
		if (g_iHold[i] % 40 > 20 && g_iHold[i] % 40 < 26)
		{
			buttons = IN_ATTACK;
		}
	}
	else if (g_iHold[i] > 0)
	{
		g_iHold[i] = 0;
		g_iShots[i]++;
		if (i == 1)
		{
			CreateTimer(0.5, Timer_AllDown, client, TIMER_FLAG_NO_MAPCHANGE);
		}
	}
	return Plugin_Changed;
}

public Action Timer_AllDown(Handle timer, int client)
{
	char name[16];
	for (int pin = 1; pin <= MaxClients; pin++)
	{
		if (IsClientInGame(pin) && IsPin(pin) && IsPlayerAlive(pin) && GetClientName(pin, name, sizeof(name))
			&& StringToInt(name[4]) <= PINS)
		{
			SDKHooks_TakeDamage(pin, client, client, 1000.0, DMG_BLAST);
		}
	}
	return Plugin_Stop;
}

public void Event_Death(Event event, const char[] name, bool dontBroadcast)
{
	int pin = GetClientOfUserId(event.GetInt("userid"));
	int attacker = GetClientOfUserId(event.GetInt("attacker"));
	if (pin != 0 && attacker != 0 && IsPin(pin) && Tester(attacker) == 2)
	{
		g_iFell++;
		LogMessage("[test] a real ball of T2 knocked down pin %i", g_iFell);
	}
}

// Unload ------------------------------------------------------------------------------------------------------------

static void Left(bool good, const char[] what)
{
	LogMessage("[test] %s: unload, %s", good ? "ok" : "FAIL", what);
}

/** T1 bowls alone. The plugin goes when he has points and the next ball is in his hands. */
public Action Command_Unload(int args)
{
	int client = g_iTester[1];
	if (client == 0 || !IsClientInGame(client))
	{
		Left(false, "T1 is not here");
		return Plugin_Handled;
	}
	FakeClientCommand(client, "sm_bowl 1");
	FakeClientCommand(client, "sm_ready");
	g_iUnloadWait = 0;
	CreateTimer(0.1, Timer_Unload, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
	return Plugin_Handled;
}

public Action Timer_Unload(Handle timer)
{
	int client = g_iTester[1];
	if (++g_iUnloadWait > 600 || !IsClientInGame(client))
	{
		Left(false, "T1 did not get a second turn");
		return Plugin_Stop;
	}
	int ball = Ball(client);
	if (ball == -1 || GetEntProp(ball, Prop_Send, "m_iClip1") <= 0 || GetEntProp(client, Prop_Send, "m_nStreaks", _, 0) <= 0)
	{
		return Plugin_Continue;
	}
	LogMessage("[test] T1 has the ball and %i points, the plugin is unloaded now", GetEntProp(client, Prop_Send, "m_nStreaks", _, 0));
	ServerCommand("sm plugins unload bowling");
	CreateTimer(4.0, Timer_Unloaded, _, TIMER_FLAG_NO_MAPCHANGE);
	return Plugin_Stop;
}

public Action Timer_Unloaded(Handle timer)
{
	int client = g_iTester[1];
	Left(FindPluginByFile("bowling.smx") == null, "the plugin is gone");
	Left(Pins() == 0, "no pin is left");
	if (IsClientInGame(client) && IsPlayerAlive(client))
	{
		Left(Ball(client) == -1 && GetPlayerWeaponSlot(client, 2) != -1, "the bowler has his own weapons");
		Left(!TF2_IsPlayerInCondition(client, TFCond_HalloweenCritCandy), "the bowler has no crits");
		Left((GetEntProp(client, Prop_Send, "m_iHideHUD") & (1 << 3)) == 0, "the bowler sees his health");
		Left(GetEntProp(client, Prop_Send, "m_nStreaks", _, 0) == 0, "the bowler has no points at his name");
	}
	else
	{
		Left(false, "T1 is alive");
	}

	int effects;
	for (int entity = -1; (entity = FindEntityByClassname(entity, "info_particle_system")) != -1;)
	{
		if (GetEntPropEnt(entity, Prop_Data, "m_hMoveParent") == client)
		{
			effects++;
		}
	}
	Left(effects == 0, "the bowler has no effect on him");

	static const char rules[][] = { "tf_playergib", "mp_autoteambalance", "mp_teams_unbalance_limit" };
	char value[16];
	for (int i = 0; i < sizeof(rules); i++)
	{
		ConVar rule = FindConVar(rules[i]);
		rule.GetDefault(value, sizeof(value));
		Left(rule.IntValue == StringToInt(value), rules[i]);
	}

	for (int i = 1; i <= TESTERS; i++)
	{
		g_iTester[i] = 0; // the plugin takes all bots off the server when it loads
	}
	ServerCommand("sm plugins load bowling");
	LogMessage("[test] unload: done");
	return Plugin_Stop;
}

// Shared ------------------------------------------------------------------------------------------------------------
//
// S1 starts on RED and bowls alone on lane 1. His clip is filled again in every frame, as a farm perk does. S2 is on
// BLU, never bowls, and hits the pins and S1. A new round starts in the turn of S1. Then the server fills up.

int g_iStep;
int g_iWait;
float g_fAsked;                    // when the new round was asked for
float g_vWas[MAXPLAYERS + 1][3];   // where the pins and S1 stood before it
bool g_bStood[MAXPLAYERS + 1];

static void Result(bool good, const char[] what)
{
	LogMessage("[test] %s: shared, %s", good ? "ok" : "FAIL", what);
}

static int Pins(int &standing = 0)
{
	int count;
	standing = 0;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && IsPin(client))
		{
			count++;
			standing += IsPlayerAlive(client) ? 1 : 0;
		}
	}
	return count;
}

static int StandingPin()
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && IsPin(client) && IsPlayerAlive(client))
		{
			return client;
		}
	}
	return 0;
}

static int FindShared(const char[] wanted)
{
	char name[16];
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && GetClientName(client, name, sizeof(name)) && StrEqual(name, wanted) && IsPlayerAlive(client))
		{
			return client;
		}
	}
	return 0;
}

public Action Timer_SharedBots(Handle timer)
{
	FindConVar("bowling_bots").SetInt(1);
	FindConVar("bowling_roll_time").SetFloat(10.0);
	FindConVar("mp_autoteambalance").SetInt(0);
	ServerCommand("tf_bot_add 1 demoman red easy S1 noquota");
	ServerCommand("tf_bot_add 1 heavyweapons blue easy S2 noquota");
	g_iStep = 0;
	g_iWait = 0;
	CreateTimer(0.5, Timer_Shared, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
	return Plugin_Stop;
}

/** One step after the other. A step that takes too long is a mistake. */
public Action Timer_Shared(Handle timer)
{
	int s1 = g_iShared[1], s2 = g_iShared[2], standing;
	if (++g_iWait > 120)
	{
		LogMessage("[test] FAIL: shared, step %i did not end, %i pins are in the server", g_iStep, Pins());
		return Plugin_Stop;
	}
	switch (g_iStep)
	{
		case 0:
		{
			g_iShared[1] = FindShared("S1");
			g_iShared[2] = FindShared("S2");
			if (g_iShared[1] == 0 || g_iShared[2] == 0)
			{
				return Plugin_Continue;
			}
			Result(Pins() == 0, "no pins before a match");
			Result(GetClientTeam(g_iShared[1]) == 2, "S1 stays on RED until he bowls");
			FakeClientCommand(g_iShared[1], "sm_bowl 1");
			Result(GetClientTeam(g_iShared[1]) == 3, "a bowler goes to BLU");
			FakeClientCommand(g_iShared[1], "sm_ready");
		}
		case 1:
		{
			if (!IsPlayerAlive(s1) || Ball(s1) == -1)
			{
				return Plugin_Continue;
			}
			int pins = Pins(standing);
			Result(pins == PINS && standing == PINS, "ten pins stand for one lane");
			int pin = StandingPin();
			if (pin != 0 && IsPlayerAlive(s2))
			{
				SDKHooks_TakeDamage(pin, s2, s2, 1000.0, DMG_BLAST, _, _, _, false);
				Result(IsPlayerAlive(pin), "somebody who does not bowl fells no pin");
				int health = GetClientHealth(s1);
				SetEntProp(s1, Prop_Data, "m_takedamage", 2);
				SDKHooks_TakeDamage(s1, s2, s2, 50.0, DMG_BULLET, _, _, _, false);
				Result(GetClientHealth(s1) == health, "nobody hurts the bowler in his turn");
				SDKHooks_TakeDamage(pin, s1, s1, 1000.0, DMG_BLAST, _, _, _, false);
				Result(!IsPlayerAlive(pin), "the bowler fells a pin");
			}
			else
			{
				Result(false, "a pin and S2 are there");
			}
			for (int client = 1; client <= MaxClients; client++)
			{
				g_bStood[client] = IsClientInGame(client) && IsPlayerAlive(client) && (IsPin(client) || client == s1);
				if (g_bStood[client])
				{
					GetClientAbsOrigin(client, g_vWas[client]);
				}
			}
			g_fAsked = GetGameTime();
			ServerCommand("mp_restartgame 1");
		}
		case 2:
		{
			if (g_fRound <= g_fAsked || GetGameTime() - g_fRound < 0.3)
			{
				return Plugin_Continue;
			}
			int back, wrong;
			float position[3];
			for (int client = 1; client <= MaxClients; client++)
			{
				if (!IsClientInGame(client) || !IsPlayerAlive(client) || !(IsPin(client) || client == s1))
				{
					continue;
				}
				GetClientAbsOrigin(client, position);
				if (g_bStood[client] && GetVectorDistance(position, g_vWas[client]) < 50.0)
				{
					back++;
				}
				else
				{
					wrong++;
				}
			}
			LogMessage("[test] shared: after the new round %i of %i are where they were, %i are not", back, PINS, wrong);
			Result(back == PINS && wrong == 0, "nine pins and the bowler are back in place after a new round");
			Result(Ball(s1) != -1, "the bowler has the ball after a new round");
		}
		case 3:
		{
			// Two frames of real balls, then everybody else joins.
			if (g_iWait < 80)
			{
				return Plugin_Continue;
			}
			char name[16];
			for (int free = MaxClients - GetClientCount(false); free > 1; free--)
			{
				FormatEx(name, sizeof(name), "Guest%i", free);
				CreateFakeClient(name);
			}
			LogMessage("[test] shared: %i of %i slots are taken, %i by pins", GetClientCount(false), MaxClients, Pins());
		}
		case 4:
		{
			if (Pins() != 0)
			{
				return Plugin_Continue;
			}
			Result(true, "the pins leave when people need the slots");
			char name[16];
			for (int client = 1, more = 6; client <= MaxClients && more > 0; client++)
			{
				if (!IsClientConnected(client))
				{
					FormatEx(name, sizeof(name), "Late%i", more--);
					CreateFakeClient(name);
				}
			}
			FakeClientCommand(s1, "sm_bowl 1");
			FakeClientCommand(s1, "sm_ready");
		}
		case 5:
		{
			if (g_iWait < 8)
			{
				return Plugin_Continue;
			}
			Result(Pins() == 0, "no match without free slots");
			Result(IsClientInGame(s1) && IsClientInGame(s2), "nobody was kicked for a pin");
			char name[16];
			for (int client = 1; client <= MaxClients; client++)
			{
				if (IsClientInGame(client) && GetClientName(client, name, sizeof(name))
					&& (StrContains(name, "Guest") == 0 || StrContains(name, "Late") == 0))
				{
					KickClientEx(client);
				}
			}
			LogMessage("[test] shared: done");
			return Plugin_Stop;
		}
	}
	g_iStep++;
	g_iWait = 0;
	return Plugin_Continue;
}

static Action Shared_Shoot(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	static int hold;
	buttons = 0;
	impulse = 0;
	weapon = 0;
	vel = { 0.0, 0.0, 0.0 };
	int cannon = Ball(client);
	if (cannon == -1 || g_iStep < 3)
	{
		return Plugin_Changed;
	}
	SetEntProp(cannon, Prop_Send, "m_iClip1", 4);
	angles = { 1.0, 90.0, 0.0 };
	TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
	hold++;
	if (hold % 40 > 20 && hold % 40 < 26)
	{
		buttons = IN_ATTACK;
	}
	return Plugin_Changed;
}
