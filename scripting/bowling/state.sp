// What a lane and a bowler are.

#define LANES 2
#define PINS 10                // on one lane
#define PIN_TOTAL 20
#define FRAMES 10
#define LANE_PLAYERS 6
#define MAX_ROLLS 21           // 9 frames of 2 balls and a last one of 3

#define TICK 0.1
#define RACK_TIME 1.2          // the pins stand up in this time, one per tick
#define EXIT_TIME 1.7          // the player stays on the lane this long after his last ball; less than bowling_next_time
#define OVER_TIME 3.0          // from the last turn to the result
#define BALL_MIN 1.2           // pins may still fall this long after the ball was rolled
#define BALL_MAX 6.0           // a ball counts after this time, whatever it does

enum LaneState
{
	Lane_Open = 0,             // nobody is here
	Lane_Waiting,              // waiting for more players, or for everybody to be ready
	Lane_Countdown,
	Lane_Next,                 // the next player is picked and goes to the lane soon
	Lane_Rack,                 // new pins stand up for his next ball, in the last frame
	Lane_Aim,                  // he has the ball
	Lane_Roll,                 // the ball is rolling
	Lane_Over                  // the last turn is played, the result comes next
}

enum struct Lane
{
	LaneState state;
	float until;               // when the state ends
	int second;                // the last second of the countdown that was shown
	int frame;
	int bowler;                // user id of the player whose turn it is
	int weapon;                // entity reference of his Loose Cannon
	bool thrown;               // the ball in his hands is gone
	bool died;                 // he died in this turn: it ends, also when he is alive again
	int balls;                 // rolled in this turn
	int atRack;                // of those, rolled at the pins that are up now
	int down;                  // pins that already fell of the rack in front of him
	bool bonus;                // a strike or a spare in the last frame: a third ball
	int leaver;                // user id of the player who goes back behind the lane at leaveAt
	float leaveAt;
}

enum struct Bowler
{
	int lane;                  // 0: not on a lane
	bool ready;
	bool played;               // had his turn in this frame
	int idle;                  // turns without a rolled ball
	int rolls[MAX_ROLLS];      // pins per ball; a strike is one ball, every other frame two
	int count;
	int strikes;
	int spares;
}

Lane g_Lane[LANES + 1];
Bowler g_Bowler[MAXPLAYERS + 1];
int g_iBest[MAXPLAYERS + 1] = { -1, ... };   // best score in the database, -1: not known

bool g_bActive;                // this map is a bowling map
bool g_bReady;                 // server.cfg was read on this map
bool g_bShared;                // bowling_shared on this map: people do other things here as well

ConVar g_cvMaxPlayers;
ConVar g_cvWaitTime;
ConVar g_cvRollTime;
ConVar g_cvIdleTurns;
ConVar g_cvBots;
ConVar g_cvShared;
ConVar g_cvPinHealth;
ConVar g_cvCountdown;
ConVar g_cvNextTime;
ConVar g_cvFreeSlots;

void Lane_Clear(int lane)
{
	Lane empty;
	g_Lane[lane] = empty;
}

void Bowler_Clear(int client)
{
	Bowler empty;
	g_Bowler[client] = empty;
	g_iBest[client] = -1;
}

/** In the server, and not SourceTV or a replay bot. */
bool IsInGame(int client)
{
	return client >= 1 && client <= MaxClients && IsClientInGame(client) && !IsClientSourceTV(client) && !IsClientReplay(client);
}

/** Somebody who may bowl: a person, or a bot that is no pin when bowling_bots is on. */
bool IsPlayer(int client)
{
	return IsInGame(client) && !IsPin(client) && (!IsFakeClient(client) || g_cvBots.BoolValue);
}

bool InMatch(int lane)
{
	return g_Lane[lane].state >= Lane_Next;
}

int Lane_Count(int lane)
{
	int count;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Bowler[client].lane == lane)
		{
			count++;
		}
	}
	return count;
}

/** The lane this player stands on for his turn, or 0. */
int Lane_OfBowler(int client)
{
	int lane = g_Bowler[client].lane;
	if (lane != 0 && g_Lane[lane].state >= Lane_Rack && g_Lane[lane].state <= Lane_Roll
		&& g_Lane[lane].bowler == GetClientUserId(client))
	{
		return lane;
	}
	return 0;
}

// Server settings the mode needs, put back when the plugin or the map ends.
static const char s_sRules[][] = { "tf_playergib", "mp_autoteambalance", "mp_teams_unbalance_limit" };
static int s_iRules[sizeof(s_sRules)];
static bool s_bRules;

void ServerRules_Set()
{
	for (int i = 0; i < sizeof(s_sRules); i++)
	{
		ConVar rule = FindConVar(s_sRules[i]);
		if (!s_bRules)
		{
			s_iRules[i] = rule.IntValue;
		}
		if (i > 0 || !g_bShared) // with bowling_shared other people still fight: their gibs stay
		{
			rule.SetInt(0, true, false);
		}
	}
	s_bRules = true;
	AddServerTag("bowling");
}

void ServerRules_Restore()
{
	if (!s_bRules)
	{
		return;
	}
	for (int i = 0; i < sizeof(s_sRules); i++)
	{
		FindConVar(s_sRules[i]).SetInt(s_iRules[i], true, false);
	}
	s_bRules = false;
	RemoveServerTag("bowling");
}
