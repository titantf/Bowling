// A lane from the first player to the last pin.
//
//   Open -> Waiting -> Countdown -> Next -> Aim -> Roll -> Aim (another ball) or Next (the next player)
//                                                           (new pins in the last frame: Rack before Aim)
//                                                        -> Over after the last turn of frame 10 -> Open
//
// Lane_Tick runs ten times a second. Every state ends at a time, or when its player is gone.

void Lane_Tick(int lane, float now)
{
	if (g_Lane[lane].leaver != 0 && now >= g_Lane[lane].leaveAt)
	{
		Turn_Exit(lane);
	}

	int client = GetClientOfUserId(g_Lane[lane].bowler);
	bool due = now >= g_Lane[lane].until;
	bool rack = !due && now >= g_Lane[lane].until - RACK_TIME; // time to stand the pins up, one per tick
	switch (g_Lane[lane].state)
	{
		case Lane_Waiting:
		{
			int count = Lane_Count(lane);
			if (due || count >= g_cvMaxPlayers.IntValue || Lane_Ready(lane) == count)
			{
				Lane_StartCountdown(lane, now);
			}
		}
		case Lane_Countdown:
		{
			int second = RoundToCeil(g_Lane[lane].until - now);
			if (second != g_Lane[lane].second && second >= 0)
			{
				g_Lane[lane].second = second;
				Hud_Countdown(lane, second);
			}
			if (due)
			{
				Lane_StartMatch(lane);
			}
			else if (rack)
			{
				Pins_StandNext(lane);
			}
		}
		case Lane_Next:
		{
			if (due)
			{
				Lane_StartTurn(lane, client);
			}
			else if (rack)
			{
				Pins_StandNext(lane);
			}
		}
		case Lane_Rack:
		{
			if (!Lane_CanBowl(lane, client))
			{
				Lane_EndTurn(lane);
			}
			else if (due)
			{
				Lane_NextBall(lane, client, true);
			}
			else
			{
				Pins_StandNext(lane);
			}
		}
		case Lane_Aim:
		{
			if (!Lane_CanBowl(lane, client))
			{
				Lane_EndTurn(lane);
			}
			else if (Turn_BallGone(lane))
			{
				g_Lane[lane].state = Lane_Roll;
				g_Lane[lane].until = now + BALL_MAX;
				g_Lane[lane].balls++;
				g_Lane[lane].atRack++;
			}
			else if (due)
			{
				Lane_EndTurn(lane);
			}
			else
			{
				if (g_bShared)
				{
					Turn_KeepOnLane(client, lane);
				}
				if (Turn_BallLost(lane))
				{
					Turn_GiveBall(client, lane);
				}
			}
		}
		case Lane_Roll:
		{
			if (due || (now >= g_Lane[lane].until - BALL_MAX + BALL_MIN && !Turn_BallRolls(client)))
			{
				Lane_CountBall(lane, client);
			}
		}
		case Lane_Over:
		{
			if (due)
			{
				Lane_EndMatch(lane);
			}
		}
	}
}

/** The player of the turn is here and did not die in it. */
static bool Lane_CanBowl(int lane, int client)
{
	return IsInGame(client) && IsPlayerAlive(client) && !g_Lane[lane].died;
}

/**
 * The game put everybody at their spawn: a new round, or the end of its wait for players. The pins go back to their
 * spots and the player of the turn to the lane.
 */
public void Frame_RoundStart(any data)
{
	for (int lane = 1; g_bActive && lane <= LANES; lane++)
	{
		if (g_Lane[lane].state < Lane_Countdown)
		{
			continue;
		}
		Pins_Rack(lane, false);
		int client = GetClientOfUserId(g_Lane[lane].bowler);
		if (client == 0 || Lane_OfBowler(client) != lane)
		{
			continue;
		}
		if (!Turn_Enter(client, lane))
		{
			Lane_EndTurn(lane);
		}
		else if (g_Lane[lane].state == Lane_Aim)
		{
			g_Lane[lane].until = GetGameTime() + g_cvRollTime.FloatValue;
		}
		else
		{
			Turn_TakeBall(lane); // his last ball is not counted yet
		}
	}
}

int Lane_Ready(int lane)
{
	int count;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Bowler[client].lane == lane && g_Bowler[client].ready)
		{
			count++;
		}
	}
	return count;
}

/** Balls the player can still roll in this turn, with the one in his hands. */
int Lane_BallsLeft(int lane)
{
	return (g_Lane[lane].bonus ? 3 : 2) - g_Lane[lane].balls;
}

void Lane_Join(int client, int lane)
{
	int max = g_cvMaxPlayers.IntValue;
	if (!g_bLanesKnown)
	{
		Chat(client, "%t", "No lanes");
	}
	else if (TF2_GetClientTeam(client) <= TFTeam_Spectator)
	{
		Chat(client, "%t", "Join a team");
	}
	else if (g_Bowler[client].lane == lane)
	{
		Chat(client, "%t", "Already in lane", lane);
	}
	else if (InMatch(lane))
	{
		Chat(client, "%t", "Match in progress");
		Menus_Lanes(client);
	}
	else if (Lane_Count(lane) >= max)
	{
		Chat(client, "%t", "Lane full", lane);
		Menus_Lanes(client);
	}
	else if (Lane_OfBowler(client) != 0)
	{
		Chat(client, "%t", "Leave after turn");
	}
	else if (g_bShared && g_Lane[lane].state == Lane_Open && Pins_SlotsFree(true) < Pins_SlotsNeeded(PINS))
	{
		Chat(client, "%t", "No pins", Pins_SlotsNeeded(PINS));
	}
	else
	{
		Lane_Leave(client);
		if (g_bShared && TF2_GetClientTeam(client) == TFTeam_Red)
		{
			ChangeClientTeam(client, view_as<int>(TFTeam_Blue)); // RED is the pins' team
			Chat(client, "%t", "Bowlers are BLU");
		}
		if (g_Lane[lane].state == Lane_Open)
		{
			g_Lane[lane].state = Lane_Waiting;
			g_Lane[lane].until = GetGameTime() + g_cvWaitTime.FloatValue;
		}
		Bowler_Clear(client);
		g_Bowler[client].lane = lane;
		ChatLane(lane, "%t", "Joined lane", client, lane);
		Scores_Load(client);
	}
}

/** Takes a player off his lane, for whatever reason. A match goes on without him. */
void Lane_Leave(int client, bool idle = false)
{
	int lane = g_Bowler[client].lane;
	if (lane == 0)
	{
		return;
	}
	ChatLane(lane, "%t", idle ? "Left lane idle" : "Left lane", client, lane);

	bool turn = InMatch(lane) && g_Lane[lane].bowler == GetClientUserId(client);
	if (turn && Lane_OfBowler(client) != 0)
	{
		Lane_SendBack(lane);
	}
	SetEntProp(client, Prop_Send, "m_nStreaks", 0, _, 0);
	Bowler_Clear(client);

	if (Lane_Count(lane) == 0)
	{
		if (InMatch(lane))
		{
			LogMessage("Bowling: lane %i, everybody left in frame %i, the lane is open again.", lane, g_Lane[lane].frame);
			ChatAll("%t", "Match over", lane);
		}
		Lane_Reset(lane);
	}
	else if (turn && g_Lane[lane].state != Lane_Over)
	{
		Lane_NextTurn(lane);
	}
}

/** Opens the lane again: nobody is on it and its pins are away. */
void Lane_Reset(int lane)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Bowler[client].lane == lane)
		{
			if (Lane_OfBowler(client) != 0)
			{
				Lane_SendBack(lane);
			}
			SetEntProp(client, Prop_Send, "m_nStreaks", 0, _, 0); // the score
			Bowler_Clear(client);
		}
	}
	int leaver = g_Lane[lane].leaver;
	float leaveAt = g_Lane[lane].leaveAt;
	Lane_Clear(lane);
	g_Lane[lane].leaver = leaver; // he is still on his way back
	g_Lane[lane].leaveAt = leaveAt;
	Pins_Away(lane);
	Pins_Drop();
}

static void Lane_StartCountdown(int lane, float now)
{
	if (g_bShared && Pins_SlotsFree(false) < Pins_SlotsNeeded(PINS))
	{
		LogMessage("Bowling: lane %i, no match, only %i slots are free.", lane, Pins_SlotsFree(false));
		ChatLane(lane, "%t", "No pins", Pins_SlotsNeeded(PINS));
		Lane_Reset(lane);
		return;
	}
	g_Lane[lane].state = Lane_Countdown;
	g_Lane[lane].until = now + g_cvCountdown.FloatValue;
	g_Lane[lane].second = -1;
	Pins_Connect(false);
	ChatLane(lane, "%t", "Match soon", g_cvCountdown.IntValue);
	int count = Lane_Count(lane), max = g_cvMaxPlayers.IntValue;
	if (count < max)
	{
		ChatAll("%t", "Match soon all", lane, g_cvCountdown.IntValue, count, max);
	}
}

static void Lane_StartMatch(int lane)
{
	int standing = Pins_Rack(lane, true);
	if (standing < PINS)
	{
		LogError("Bowling: lane %i has %i of %i pins, the match cannot start.", lane, standing, PINS);
		ChatLane(lane, "%t", "No pins", PIN_TOTAL);
		Lane_Reset(lane);
		return;
	}
	LogMessage("Bowling: lane %i, match started with %i player(s), %i of %i pins standing, %i pins in the server.", lane,
		Lane_Count(lane), standing, PINS, Pins_InServer());
	g_Lane[lane].frame = 1;
	g_Lane[lane].bowler = 0;
	Lane_NextTurn(lane);
}

/** Picks the next player, or the next frame when everybody had a turn. */
static void Lane_NextTurn(int lane)
{
	int next = Lane_FirstWaiting(lane);
	if (next == 0)
	{
		for (int client = 1; client <= MaxClients; client++)
		{
			if (g_Bowler[client].lane == lane)
			{
				g_Bowler[client].played = false;
			}
		}
		g_Lane[lane].frame++;
		if (g_Lane[lane].frame <= FRAMES)
		{
			LogMessage("Bowling: lane %i, frame %i of %i.", lane, g_Lane[lane].frame, FRAMES);
			next = Lane_FirstWaiting(lane);
		}
	}

	g_Lane[lane].balls = 0;
	g_Lane[lane].atRack = 0;
	g_Lane[lane].down = 0;
	g_Lane[lane].bonus = false;
	g_Lane[lane].weapon = 0;
	g_Lane[lane].died = false;
	if (next == 0)
	{
		g_Lane[lane].bowler = 0;
		g_Lane[lane].state = Lane_Over;
		g_Lane[lane].until = GetGameTime() + OVER_TIME;
		return;
	}
	g_Lane[lane].bowler = GetClientUserId(next);
	g_Lane[lane].state = Lane_Next;
	g_Lane[lane].until = GetGameTime() + g_cvNextTime.FloatValue;
}

static int Lane_FirstWaiting(int lane)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Bowler[client].lane == lane && !g_Bowler[client].played)
		{
			return client;
		}
	}
	return 0;
}

static void Lane_StartTurn(int lane, int client)
{
	if (!IsInGame(client) || g_Bowler[client].lane != lane)
	{
		Lane_NextTurn(lane);
		return;
	}

	Pins_Rack(lane, true);
	g_Lane[lane].state = Lane_Aim;
	g_Lane[lane].until = GetGameTime() + g_cvRollTime.FloatValue;
	if (!Turn_Enter(client, lane))
	{
		Lane_EndTurn(lane);
		return;
	}
	Chat(client, "%t", g_Lane[lane].frame == FRAMES ? "Your turn last" : "Your turn");
	if (g_Bowler[client].idle + 1 >= g_cvIdleTurns.IntValue)
	{
		Chat(client, "%t", "Idle warning");
	}
}

/** The ball is done: count what fell, then give another ball or end the turn. */
static void Lane_CountBall(int lane, int client)
{
	if (!IsInGame(client))
	{
		Lane_EndTurn(lane);
		return;
	}

	int standing = Pins_Standing(lane);
	int fell = PINS - standing - g_Lane[lane].down;
	bool allDown = standing == 0;
	Score_Add(client, fell);
	g_Lane[lane].down += fell;
	SetEntProp(client, Prop_Send, "m_nStreaks", Score_Of(client), _, 0);
	if (allDown)
	{
		bool strike = g_Lane[lane].atRack == 1;
		if (strike)
		{
			g_Bowler[client].strikes++;
		}
		else
		{
			g_Bowler[client].spares++;
		}
		Hud_Mark(client, strike);
	}

	bool newRack;
	bool another = Score_AnotherBall(g_Lane[lane].frame, g_Lane[lane].balls, allDown, g_Lane[lane].bonus, newRack);
	if (!another || !Lane_CanBowl(lane, client))
	{
		Lane_EndTurn(lane);
		return;
	}
	if (newRack)
	{
		g_Lane[lane].bonus = true;
		g_Lane[lane].atRack = 0;
		g_Lane[lane].down = 0;
		g_Lane[lane].state = Lane_Rack;
		g_Lane[lane].until = GetGameTime() + RACK_TIME;
		return;
	}
	Lane_NextBall(lane, client, false);
}

/** Another ball in the same turn. */
static void Lane_NextBall(int lane, int client, bool newRack)
{
	Pins_Rack(lane, newRack);
	if (!Turn_GiveBall(client, lane))
	{
		Lane_EndTurn(lane);
		return;
	}
	g_Lane[lane].state = Lane_Aim;
	g_Lane[lane].until = GetGameTime() + g_cvRollTime.FloatValue;
	Hud_Balls(client, lane);
}

/** The turn is over: write the frame down and go to the next player. */
static void Lane_EndTurn(int lane)
{
	int client = GetClientOfUserId(g_Lane[lane].bowler);
	int balls = g_Lane[lane].balls;
	if (!IsInGame(client))
	{
		Lane_NextTurn(lane);
		return;
	}

	// A frame is two balls, or one with a strike: the balls that were not rolled hit nothing.
	bool strike = balls == 1 && g_Lane[lane].down == PINS;
	if (g_Lane[lane].frame < FRAMES && !strike)
	{
		for (int i = balls; i < 2; i++)
		{
			Score_Add(client, 0);
		}
	}

	bool idle = balls == 0; // one ball is enough, in frame 10 too
	g_Bowler[client].idle = idle ? g_Bowler[client].idle + 1 : 0;
	g_Bowler[client].played = true;
	LogMessage("Bowling: lane %i, frame %i, %N rolled %i ball(s), score %i, inactive: %s (%i of %i).", lane,
		g_Lane[lane].frame, client, balls, Score_Of(client), idle ? "yes" : "no", g_Bowler[client].idle, g_cvIdleTurns.IntValue);

	g_Lane[lane].state = Lane_Next;
	Lane_SendBack(lane, EXIT_TIME);
	if (g_Bowler[client].idle >= g_cvIdleTurns.IntValue)
	{
		Lane_Leave(client, true);
		return;
	}
	if (idle)
	{
		Chat(client, "%t", "Too slow");
	}
	Lane_NextTurn(lane);
}

/** The player of the turn goes back behind the lane, after a moment to see his pins fall. */
static void Lane_SendBack(int lane, float delay = 0.0)
{
	Turn_TakeBall(lane); // no ball after the turn
	g_Lane[lane].leaver = g_Lane[lane].bowler;
	g_Lane[lane].leaveAt = GetGameTime() + delay;
}

static void Lane_EndMatch(int lane)
{
	int order[MAXPLAYERS + 1], count;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Bowler[client].lane == lane && IsInGame(client))
		{
			order[count++] = client;
		}
	}
	SortCustom1D(order, count, Sort_ByScore);

	int saved;
	for (int i = 0; i < count; i++)
	{
		if (Score_Of(order[i]) > 0 && Scores_Save(order[i]))
		{
			saved++;
		}
	}
	LogMessage("Bowling: lane %i, match ended after %i of %i frames, %i player(s), %i score(s) go to the database.", lane,
		FRAMES, FRAMES, count, saved);
	Hud_Result(lane, order, count);
	Lane_Reset(lane);
}

public int Sort_ByScore(int a, int b, const int[] order, Handle data)
{
	return Score_Of(b) - Score_Of(a);
}
