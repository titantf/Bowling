// The pins: 20 fake clients named Pin#1 to Pin#20, the first ten on lane 1. A pin that is not in use, or fell, is
// in spectate. With bowling_shared the ten pins of a lane join for a match and leave after it.

static int s_iPin[PIN_TOTAL + 1];              // client of each pin, 0: not in the server
static int s_iNumber[MAXPLAYERS + 1];          // pin number of each client, 0: no pin
static int s_iJoining;                         // the pin that is being added right now
static bool s_bPending;
static bool s_bHold[LANES + 1];                // the pin check needs this lane's pins
static bool s_bLeaving;                        // pins are being taken off the server right now
static int s_iAlpha = 255;

bool IsPin(int client)
{
	return s_iNumber[client] != 0;
}

int Pins_Lane(int client)
{
	return (s_iNumber[client] - 1) / PINS + 1;
}

int Pins_Client(int lane, int pin)
{
	return s_iPin[(lane - 1) * PINS + pin];
}

int Pins_InServer()
{
	int count;
	for (int i = 1; i <= PIN_TOTAL; i++)
	{
		if (s_iPin[i] != 0)
		{
			count++;
		}
	}
	return count;
}

/** How many should be in the server now. */
static int Pins_Expected()
{
	int count;
	for (int lane = 1; lane <= LANES; lane++)
	{
		if (Pins_Wanted(lane))
		{
			count += PINS;
		}
	}
	return count;
}

/** Pins that should be in the server and are not. Not expected less in the server: pins of the other lane may be about to leave. */
static int Pins_Missing()
{
	int count;
	for (int i = 1; i <= PIN_TOTAL; i++)
	{
		if (s_iPin[i] == 0 && Pins_Wanted((i - 1) / PINS + 1))
		{
			count++;
		}
	}
	return count;
}

static bool Pins_Wanted(int lane)
{
	return !g_bShared || s_bHold[lane] || g_Lane[lane].state >= Lane_Countdown;
}

void Pins_Hold(int lane, bool hold)
{
	s_bHold[lane] = hold;
	Pins_Drop();
}

/** Free slots when all pins that are due have joined or left; also less those of lanes that wait for players. */
int Pins_SlotsFree(bool waiting)
{
	int slots = MaxClients - Pins_Expected() + Pins_InServer();
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientConnected(client))
		{
			slots--;
		}
	}
	for (int lane = 1; waiting && lane <= LANES; lane++)
	{
		if (g_Lane[lane].state == Lane_Waiting)
		{
			slots -= PINS;
		}
	}
	return slots;
}

/** bowling_shared: free slots that this many pins need to join: two more than a match must keep, or it may end at once. */
int Pins_SlotsNeeded(int pins)
{
	return pins + g_cvFreeSlots.IntValue + 2;
}

/** bowling_shared: people never wait for a slot that a pin has. */
void Pins_MakeRoom()
{
	if (Pins_InServer() == 0 || Pins_SlotsFree(false) >= g_cvFreeSlots.IntValue)
	{
		return;
	}
	for (int lane = LANES; lane >= 1; lane--)
	{
		if (g_Lane[lane].state >= Lane_Countdown)
		{
			LogMessage("Bowling: lane %i, the match ends, people need the slots of its pins.", lane);
			ChatLane(lane, "%t", "Pins make room", lane);
			Lane_Reset(lane);
			return;
		}
	}
}

/** Takes the pins of lanes without a match off the server on the next frame, never from inside a client callback. */
void Pins_Drop()
{
	if (g_bShared)
	{
		RequestFrame(Frame_DropPins);
	}
}

public void Frame_DropPins(any data)
{
	if (!g_bActive || !g_bShared)
	{
		return;
	}
	int left;
	s_bLeaving = true;
	for (int i = 1; i <= PIN_TOTAL; i++)
	{
		if (s_iPin[i] != 0 && !Pins_Wanted((i - 1) / PINS + 1))
		{
			KickClientEx(s_iPin[i]);
			left++;
		}
	}
	s_bLeaving = false;
	if (left > 0)
	{
		LogMessage("Bowling: %i pins left, %i of %i slots are free.", left, Pins_SlotsFree(false), MaxClients);
	}
}

/** A pin is joining or leaving right now: not a line in everybody's chat. */
bool Pins_Moving()
{
	return s_iJoining != 0 || s_bLeaving;
}

void Pins_Forget()
{
	for (int i = 1; i <= PIN_TOTAL; i++)
	{
		s_iPin[i] = 0;
	}
	for (int client = 0; client <= MAXPLAYERS; client++)
	{
		s_iNumber[client] = 0;
	}
	for (int lane = 1; lane <= LANES; lane++)
	{
		s_bHold[lane] = false;
	}
	s_bPending = false;
}

/** Called for every client that joins: is it the pin that is being added? */
bool Pins_Claim(int client)
{
	if (s_iJoining == 0 || !IsFakeClient(client))
	{
		return false;
	}
	s_iPin[s_iJoining] = client;
	s_iNumber[client] = s_iJoining;
	s_iJoining = 0;
	return true;
}

void Pins_Release(int client)
{
	if (s_iNumber[client] != 0)
	{
		s_iPin[s_iNumber[client]] = 0;
		s_iNumber[client] = 0;
	}
}

void Pins_Kick()
{
	for (int i = 1; i <= PIN_TOTAL; i++)
	{
		if (s_iPin[i] != 0 && IsClientInGame(s_iPin[i]))
		{
			KickClient(s_iPin[i]);
		}
	}
	Pins_Forget();
}

/** Adds the missing pins on the next frame, never from inside a client callback. */
void Pins_Connect(bool fresh)
{
	if (fresh)
	{
		Pins_Forget();
	}
	if (fresh && !g_bShared)
	{
		// Bots of before, such as the pins of an older version. Not bot_kick: it needs sv_cheats, and changing that
		// takes an anti-cheat plugin down.
		for (int client = 1; client <= MaxClients; client++)
		{
			if (IsInGame(client) && IsFakeClient(client))
			{
				KickClientEx(client);
			}
		}
	}
	if (!s_bPending && Pins_Missing() > 0)
	{
		s_bPending = true;
		RequestFrame(Frame_AddPins);
	}
}

public void Frame_AddPins(any data)
{
	s_bPending = false;
	if (g_bActive)
	{
		Pins_Add();
	}
}

static void Pins_Add()
{
	// Plain fake clients, without bot AI: they stand still. The game's own `bot` command adds nothing with
	// sv_cheats 0 (titantf/titan#322).
	char name[16];
	int before = Pins_InServer();
	for (int i = 1; i <= PIN_TOTAL; i++)
	{
		if (s_iPin[i] != 0 || !Pins_Wanted((i - 1) / PINS + 1))
		{
			continue;
		}
		FormatEx(name, sizeof(name), "Pin#%i", i);
		s_iJoining = i;
		int client = CreateFakeClient(name);
		if (client != 0 && s_iJoining == i)
		{
			Pins_Claim(client);
		}
		s_iJoining = 0;
		if (client == 0)
		{
			break;
		}
	}

	int count = Pins_InServer(), missing = Pins_Missing(), expected = Pins_Expected();
	if (missing > 0)
	{
		LogError("Bowling: only %i of %i pins could join, the server has %i slots.", expected - missing, expected, MaxClients);
	}
	else if (count > before)
	{
		LogMessage("Bowling: added %i pins (sv_cheats untouched).", count - before);
	}
}

/** A pin cannot be pushed, holds nothing and can be made see-through. */
void Pins_Dress(int client)
{
	TF2_AddCondition(client, TFCond_MegaHeal, TFCondDuration_Infinite);
	SetEntityRenderMode(client, RENDER_TRANSCOLOR);
	StripWeapons(client);
}

void Pins_StandUp(int client)
{
	if (!IsPlayerAlive(client))
	{
		ChangeClientTeam(client, view_as<int>(TFTeam_Red));
		TF2_SetPlayerClass(client, TFClass_Medic, false, true);
		SetEntProp(client, Prop_Send, "m_iDesiredPlayerClass", view_as<int>(TFClass_Medic));
		TF2_RespawnPlayer(client);
	}
}

/**
 * Stands one fallen pin up. A spawn takes the server up to 13 ms, so ten in one frame are a freeze: the lane calls this
 * once per tick before it needs the pins.
 */
void Pins_StandNext(int lane)
{
	for (int pin = 1; pin <= PINS; pin++)
	{
		int client = Pins_Client(lane, pin);
		if (client != 0 && !IsPlayerAlive(client))
		{
			Pins_StandUp(client);
			Pins_Place(client, lane, pin);
			return;
		}
	}
}

static void Pins_Place(int client, int lane, int pin)
{
	static const float still[3] = { 0.0, 0.0, 0.0 };
	TeleportEntity(client, g_vPin[lane][pin], g_vPinAngles[lane], still);
	SetEntityHealth(client, g_cvPinHealth.IntValue);
}

/**
 * Puts the pins of a lane on their spots.
 *
 * @param all  also the fallen ones; false leaves those away
 * @return     how many stand
 */
int Pins_Rack(int lane, bool all)
{
	if (all && Pins_Missing() > 0)
	{
		Pins_Add();
	}

	for (int pin = 1; pin <= PINS; pin++)
	{
		int client = Pins_Client(lane, pin);
		if (client == 0)
		{
			continue;
		}
		if (!IsPlayerAlive(client))
		{
			if (!all)
			{
				continue;
			}
			Pins_StandUp(client);
		}
		Pins_Place(client, lane, pin);
	}
	return Pins_Standing(lane);
}

int Pins_Standing(int lane)
{
	int count;
	for (int pin = 1; pin <= PINS; pin++)
	{
		int client = Pins_Client(lane, pin);
		if (client != 0 && IsPlayerAlive(client))
		{
			count++;
		}
	}
	return count;
}

void Pins_Away(int lane)
{
	for (int pin = 1; pin <= PINS; pin++)
	{
		int client = Pins_Client(lane, pin);
		if (client != 0 && IsClientInGame(client) && TF2_GetClientTeam(client) != TFTeam_Spectator)
		{
			ChangeClientTeam(client, view_as<int>(TFTeam_Spectator));
		}
	}
}

/** The standing pins fade a little and come back. Called ten times a second. */
void Pins_Pulse()
{
	if (!InMatch(1) && !InMatch(2))
	{
		return;
	}

	int alpha = 225 + RoundToNearest(30.0 * Sine(GetGameTime() * 3.5));
	if (alpha == s_iAlpha)
	{
		return;
	}
	s_iAlpha = alpha;
	for (int i = 1; i <= PIN_TOTAL; i++)
	{
		if (s_iPin[i] != 0 && IsPlayerAlive(s_iPin[i]))
		{
			SetEntityRenderColor(s_iPin[i], 255, 255, 255, alpha);
		}
	}
}
