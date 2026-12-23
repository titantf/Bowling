// The pins: 20 fake clients named Pin#1 to Pin#20, the first ten on lane 1. A pin that is not in use, or fell, is
// in spectate.

#define PIN_HEALTH 150         // a Medic; one hit of the ball takes more

static int s_iPin[PIN_TOTAL + 1];              // client of each pin, 0: not in the server
static int s_iNumber[MAXPLAYERS + 1];          // pin number of each client, 0: no pin
static int s_iJoining;                         // the pin that is being added right now
static bool s_bPending;
static int s_iAlpha = 255;

bool IsPin(int client)
{
	return s_iNumber[client] != 0;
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
		// Bots of before, such as the pins of an older version. Not bot_kick: it needs sv_cheats, and changing that
		// takes an anti-cheat plugin down.
		Pins_Forget();
		for (int client = 1; client <= MaxClients; client++)
		{
			if (IsInGame(client) && IsFakeClient(client))
			{
				KickClientEx(client);
			}
		}
	}
	if (!s_bPending && Pins_InServer() < PIN_TOTAL)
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
		if (s_iPin[i] != 0)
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

	int count = Pins_InServer();
	if (count < PIN_TOTAL)
	{
		LogError("Bowling: only %i of %i pins could join, the server has %i slots.", count, PIN_TOTAL, MaxClients);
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
 * Puts the pins of a lane on their spots.
 *
 * @param all  also the fallen ones; false leaves those away
 * @return     how many stand
 */
int Pins_Rack(int lane, bool all)
{
	if (all && Pins_InServer() < PIN_TOTAL)
	{
		Pins_Add();
	}

	static const float still[3] = { 0.0, 0.0, 0.0 };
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
		TeleportEntity(client, g_vPin[lane][pin], g_vPinAngles[lane], still);
		SetEntityHealth(client, PIN_HEALTH);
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

/** The standing pins fade a little and come back. Called every frame. */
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
