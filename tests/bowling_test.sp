/**
 * Plays bowling with bots and checks the plugin. Only for tests/server.sh, never for a real server.
 *
 *   Lane 1   T1 knocks everything down with every ball: 300 points, three balls in frame 10.
 *            T2 rolls one real ball in each turn and waits, in frame 10 too: never inactive.
 *   Lane 2   T3 taunts whenever he has no ball, dies during the turn of frame 5 and leaves in frame 8.
 *            T4 never rolls: off the lane after three turns.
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

bool IsPin(int client)             // state.sp asks
{
	char name[16];
	return IsClientInGame(client) && GetClientName(client, name, sizeof(name)) && StrContains(name, "Pin#") == 0;
}

public void OnPluginStart()
{
	Test_Scoring();
	HookEvent("player_death", Event_Death);
}

public void OnMapStart()
{
	char map[64];
	GetCurrentMap(map, sizeof(map));
	if (StrContains(map, "bowl_") == 0)
	{
		CreateTimer(8.0, Timer_AddBots, _, TIMER_FLAG_NO_MAPCHANGE);
	}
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
