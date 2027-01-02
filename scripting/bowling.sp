/**
 * Bowling for Team Fortress 2
 * https://github.com/titantf/Bowling
 *
 * Two lanes, ten pins each. The pins are fake clients; the ball is the Loose Cannon's.
 *
 *   bowling/state.sp    what a lane and a bowler are
 *   bowling/text.sp     chat, hints and phrases
 *   bowling/scoring.sp  ten-pin scoring
 *   bowling/config.sp   configs/bowling/maps.cfg and the file with the settings
 *   bowling/pins.sp     the 20 pins
 *   bowling/scores.sp   high scores in the database
 *   bowling/hud.sp      scoreboard, countdown, notices, sounds
 *   bowling/turn.sp     moving a player to the lane and back, the ball in play
 *   bowling/lanes.sp    joining, turns and frames, from the first player to the last pin
 *   bowling/menus.sp    player commands
 *   bowling/admin.sp    commands to set up a map and check the pins
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <tf2>
#include <tf2_stocks>

// The release build writes this file: the version of the release.
#tryinclude <titan_build>
#if defined TITAN_BUILD_VERSION
	#define PLUGIN_VERSION TITAN_BUILD_VERSION
#else
	#define PLUGIN_VERSION "1.4"
#endif

public Plugin myinfo =
{
	name = "Bowling for TF2",
	author = "myst | titan.tf",
	description = "Brings bowling to TF2. Only works on bowl_ and bowling_ maps.",
	version = PLUGIN_VERSION,
	url = "https://github.com/titantf/Bowling"
};

#include "bowling/state.sp"
#include "bowling/text.sp"
#include "bowling/scoring.sp"
#include "bowling/config.sp"
#include "bowling/pins.sp"
#include "bowling/scores.sp"
#include "bowling/hud.sp"
#include "bowling/turn.sp"
#include "bowling/lanes.sp"
#include "bowling/menus.sp"
#include "bowling/admin.sp"

static bool s_bTold[MAXPLAYERS + 1];   // bowling_shared: how to start, once on a map

public void OnPluginStart()
{
	if (GetEngineVersion() != Engine_TF2)
	{
		SetFailState("This plugin only works in Team Fortress 2.");
	}

	LoadTranslations("common.phrases");
	LoadTranslations("bowling.phrases");

	g_cvMaxPlayers = CreateConVar("bowling_maxplayers", "6", "Most players on one lane.", FCVAR_NOTIFY, true, 1.0, true, float(LANE_PLAYERS));
	g_cvWaitTime = CreateConVar("bowling_wfp_time", "120", "Seconds a lane waits for more players before the match starts.", FCVAR_NOTIFY, true, 10.0, true, 600.0);
	g_cvRollTime = CreateConVar("bowling_roll_time", "10", "Seconds a player has to roll each ball.", FCVAR_NOTIFY, true, 5.0, true, 60.0);
	g_cvIdleTurns = CreateConVar("bowling_inactive_strikes", "3", "Turns without a rolled ball before a player is taken off the lane.", FCVAR_NOTIFY, true, 1.0, true, 10.0);
	g_cvShared = CreateConVar("bowling_shared", "0", "1 = people do other things on this server too: the pins of a lane join for a match and leave after it, everybody keeps their team, and only the player of the turn can hit a pin. Read when the map starts.", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	// The ball does 150 to a pin it hits. Its blast does at most 180, and at most 90 after the ball touched the floor,
	// with half of that at the edge: a pin with a Medic's 150 only fell to the ball itself.
	g_cvPinHealth = CreateConVar("bowling_pin_health", "125", "Health of a pin. Less = the blast of the ball fells more pins. Counts from the next ball.", FCVAR_NOTIFY, true, 1.0, true, 150.0);
	g_cvCountdown = CreateConVar("bowling_countdown", "10", "Seconds from the call for a match to its first turn.", FCVAR_NOTIFY, true, 3.0, true, 60.0);
	g_cvNextTime = CreateConVar("bowling_next_time", "3", "Seconds from one turn to the next.", FCVAR_NOTIFY, true, 2.0, true, 15.0);
	g_cvFreeSlots = CreateConVar("bowling_free_slots", "2", "With bowling_shared 1: a match ends when fewer slots than this are free for people. It starts only with two more.", FCVAR_NOTIFY, true, 1.0, true, 10.0);
	g_cvBots = CreateConVar("bowling_bots", "0", "1 lets bots that are not pins play. For testing.", _, true, 0.0, true, 1.0);
	Config_WriteSettings();
	AutoExecConfig(false, "bowling"); // false: SourceMod would write the defaults as values, over those of server.cfg

	Menus_Start();
	Admin_Start();
	Hud_Start();

	HookEvent("player_spawn", Event_PlayerSpawn);
	HookEvent("player_team", Event_PlayerTeam, EventHookMode_Pre);
	HookEventEx("player_connect_client", Event_PinMoves, EventHookMode_Pre);
	HookEventEx("player_disconnect", Event_PinMoves, EventHookMode_Pre);
	HookEvent("player_death", Event_PlayerDeathPre, EventHookMode_Pre);
	HookEvent("player_death", Event_PlayerDeath);
	HookEvent("teamplay_round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	AddCommandListener(Listener_Taunt, "taunt");
	AddCommandListener(Listener_Taunt, "+taunt");
	AddNormalSoundHook(Hook_Sound);

	Scores_Connect();
}

public void OnPluginEnd()
{
	if (!g_bActive)
	{
		return;
	}
	for (int lane = 1; lane <= LANES; lane++)
	{
		Lane_Reset(lane);
		if (g_Lane[lane].leaver != 0)
		{
			Turn_Exit(lane);
		}
	}
	Pins_Kick();
	ServerRules_Restore();
}

public void OnMapStart()
{
	// Other maps are left alone; the plugin may stay loaded there.
	g_bActive = Config_IsBowlingMap();
	g_bReady = false;
	if (!g_bActive)
	{
		return;
	}

	g_bShared = g_cvShared.BoolValue; // of the last map; OnConfigsExecuted reads it again
	Config_Load();
	Hud_Precache();
	Scores_Connect();

	for (int lane = 1; lane <= LANES; lane++)
	{
		Lane_Clear(lane);
	}
	for (int client = 1; client <= MaxClients; client++)
	{
		Bowler_Clear(client);
		if (IsInGame(client))
		{
			HookDamage(client);
		}
	}

	// One timer runs both lanes. Every state of a lane has a time at which it ends, so a lane cannot get stuck.
	CreateTimer(TICK, Timer_Tick, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

/** After server.cfg and cfg/sourcemod/bowling.cfg, which set bowling_shared. */
public void OnConfigsExecuted()
{
	if (!g_bActive)
	{
		return;
	}
	g_bShared = g_cvShared.BoolValue;
	if (g_bShared)
	{
		LogMessage("Bowling: on, shared with what else people do here. The pins of a lane join for a match, %i of %i slots are free.",
			Pins_SlotsFree(false), MaxClients);
	}
	ServerRules_Set();
	g_bReady = true;
	Pins_Connect(true);
}

public void OnMapEnd()
{
	if (!g_bActive)
	{
		return;
	}
	for (int lane = 1; lane <= LANES; lane++)
	{
		Lane_Clear(lane);
	}
	for (int client = 1; client <= MaxClients; client++)
	{
		Bowler_Clear(client);
	}
	Pins_Forget();
	ServerRules_Restore();
	g_bActive = false;
	g_bShared = false;
}

public void OnClientPutInServer(int client)
{
	if (!g_bActive)
	{
		return;
	}

	Bowler_Clear(client);
	s_bTold[client] = false;
	HookDamage(client);
	if (Pins_Claim(client))
	{
		ChangeClientTeam(client, view_as<int>(TFTeam_Spectator));
	}
	else if (IsPlayer(client) && g_bReady)
	{
		Pins_Connect(false);
	}
}

public void OnClientDisconnect(int client)
{
	if (g_bActive)
	{
		Lane_Leave(client);
		Bowler_Clear(client);
		Pins_Release(client);
	}
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (!g_bActive || !IsInGame(client))
	{
		return;
	}

	if (IsPin(client))
	{
		Pins_Dress(client);
	}
	else if (!g_bShared && IsPlayer(client) && TF2_GetClientTeam(client) == TFTeam_Red)
	{
		ChangeClientTeam(client, view_as<int>(TFTeam_Blue)); // RED is the pins' team
	}
	else if (g_bShared && !s_bTold[client] && TF2_GetClientTeam(client) > TFTeam_Spectator)
	{
		s_bTold[client] = true;
		Chat(client, "%t", "How to start");
	}
}

public Action Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (!g_bActive || !IsInGame(client))
	{
		return Plugin_Continue;
	}

	if (IsPin(client))
	{
		event.BroadcastDisabled = true; // the pins change team at every rack: not a line in chat each time
		return Plugin_Changed;
	}
	Lane_Leave(client);
	return Plugin_Continue;
}

public Action Event_PinMoves(Event event, const char[] name, bool dontBroadcast)
{
	if (!Pins_Moving())
	{
		return Plugin_Continue;
	}
	event.BroadcastDisabled = true;
	return Plugin_Changed;
}

static void HookDamage(int client)
{
	SDKUnhook(client, SDKHook_OnTakeDamage, Hook_TakeDamage);
	SDKHook(client, SDKHook_OnTakeDamage, Hook_TakeDamage);
}

/** bowling_shared: people fight around the lanes. Only the ball fells a pin, and nobody stops a turn. */
public Action Hook_TakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype)
{
	if (!g_bActive || !g_bShared || attacker <= 0 || attacker == victim)
	{
		return Plugin_Continue;
	}
	int lane = attacker <= MaxClients ? Lane_OfBowler(attacker) : 0;
	if (IsPin(victim))
	{
		return lane != 0 && lane == Pins_Lane(victim) ? Plugin_Continue : Plugin_Handled;
	}
	return lane != 0 || Lane_OfBowler(victim) != 0 ? Plugin_Handled : Plugin_Continue;
}

public Action Event_PlayerDeathPre(Event event, const char[] name, bool dontBroadcast)
{
	if (!g_bActive || (g_bShared && !IsPin(GetClientOfUserId(event.GetInt("userid")))))
	{
		return Plugin_Continue;
	}
	event.BroadcastDisabled = true;
	return Plugin_Changed;
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (!g_bActive || !IsInGame(client))
	{
		return;
	}

	if (!IsPin(client))
	{
		int lane = Lane_OfBowler(client);
		if (lane != 0 && !(event.GetInt("death_flags") & TF_DEATHFLAG_DEADRINGER))
		{
			g_Lane[lane].died = true;
		}
		if (g_bShared && lane == 0)
		{
			return;
		}
		CreateTimer(0.1, Timer_Respawn, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
		return;
	}

	int attacker = GetClientOfUserId(event.GetInt("attacker"));
	if (IsInGame(attacker) && Lane_OfBowler(attacker) != 0)
	{
		Hud_PinSounds(client);
	}
	ChangeClientTeam(client, view_as<int>(TFTeam_Spectator)); // a fallen pin is cleared away; Lane_CountBall counts what stands
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	if (g_bActive)
	{
		RequestFrame(Frame_RoundStart); // after everybody has spawned
	}
}

public Action Timer_Respawn(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (IsInGame(client) && !IsPlayerAlive(client) && TF2_GetClientTeam(client) > TFTeam_Spectator)
	{
		TF2_RespawnPlayer(client);
	}
	return Plugin_Stop;
}

public Action Timer_Tick(Handle timer)
{
	float now = GetGameTime();
	for (int lane = 1; lane <= LANES; lane++)
	{
		Lane_Tick(lane, now);
	}
	Pins_Pulse();

	static int second;
	if (second != RoundToFloor(now))
	{
		second = RoundToFloor(now);
		if (g_bShared)
		{
			Pins_MakeRoom();
		}
		Hud_EverySecond();
	}
	return Plugin_Continue;
}

public void OnEntityCreated(int entity, const char[] classname)
{
	if (!g_bActive)
	{
		return;
	}
	if (StrEqual(classname, "tf_ammo_pack") || StrEqual(classname, "tf_dropped_weapon"))
	{
		SDKHook(entity, SDKHook_Spawn, Hook_DropSpawn);
	}
	else if (StrEqual(classname, "tf_projectile_pipe"))
	{
		RequestFrame(Frame_BallSpawned, EntIndexToEntRef(entity)); // its thrower is set after the spawn
	}
}

public Action Hook_DropSpawn(int entity)
{
	if (g_bShared)
	{
		int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
		if (owner < 1 || owner > MaxClients || !IsPin(owner))
		{
			return Plugin_Continue;
		}
	}
	AcceptEntityInput(entity, "Kill");
	return Plugin_Continue;
}
