// Commands to write a map into configs/bowling/maps.cfg (docs/maps.md) and to check the pins.

void Admin_Start()
{
	RegAdminCmd("sm_teleport", Command_Teleport, ADMFLAG_GENERIC, "Puts a player or a pin where you look: sm_teleport <name>");
	RegAdminCmd("sm_getpos", Command_GetPos, ADMFLAG_GENERIC, "Where somebody stands, or the pins of a lane as lines for maps.cfg: sm_getpos [name | 1 | 2]");
	RegAdminCmd("sm_bowl_pincheck", Command_PinCheck, ADMFLAG_RCON, "Puts up the pins of both lanes, knocks one down and logs the result.");
}

/** Finds somebody by name, a pin too. A full match goes first: Pin#1 is not Pin#10. */
static int FindByName(const char[] wanted)
{
	int found;
	char name[MAX_NAME_LENGTH];
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsInGame(client))
		{
			continue;
		}
		GetClientName(client, name, sizeof(name));
		if (StrEqual(name, wanted, false))
		{
			return client;
		}
		if (found == 0 && StrContains(name, wanted, false) != -1)
		{
			found = client;
		}
	}
	return found;
}

public bool Trace_NoPlayers(int entity, int mask)
{
	return entity > MaxClients || entity == 0;
}

public Action Command_Teleport(int client, int args)
{
	if (!g_bActive || !IsInGame(client))
	{
		return Plugin_Continue;
	}
	char name[MAX_NAME_LENGTH];
	GetCmdArgString(name, sizeof(name));
	StripQuotes(name);
	TrimString(name);
	if (name[0] == '\0')
	{
		ReplyToCommand(client, "[SM] sm_teleport <name>, such as sm_teleport Pin#1");
		return Plugin_Handled;
	}
	int target = FindByName(name);
	if (target == 0)
	{
		ReplyToCommand(client, "[SM] Nobody here is called %s.", name);
		return Plugin_Handled;
	}

	float eye[3], angles[3], spot[3];
	GetClientEyePosition(client, eye);
	GetClientEyeAngles(client, angles);
	Handle trace = TR_TraceRayFilterEx(eye, angles, MASK_PLAYERSOLID, RayType_Infinite, Trace_NoPlayers);
	bool hit = TR_DidHit(trace);
	TR_GetEndPosition(spot, trace);
	delete trace;
	if (!hit)
	{
		ReplyToCommand(client, "[SM] Look at the floor.");
		return Plugin_Handled;
	}

	if (IsPin(target))
	{
		Pins_StandUp(target);
	}
	if (!IsPlayerAlive(target))
	{
		ReplyToCommand(client, "[SM] %N is dead.", target);
		return Plugin_Handled;
	}
	spot[2] += 1.0;
	TeleportEntity(target, spot);
	ReplyToCommand(client, "[SM] %N is at %.2f %.2f %.2f.", target, spot[0], spot[1], spot[2]);
	return Plugin_Handled;
}

static void PrintLines(int client, const char[] key, const float vec[3])
{
	static const char axes[] = "xyz";
	for (int i = 0; i < 3; i++)
	{
		PrintToConsole(client, "\"%s_%c\"	\"%f\"", key, axes[i], vec[i]);
	}
}

public Action Command_GetPos(int client, int args)
{
	if (!g_bActive || !IsInGame(client))
	{
		return Plugin_Continue;
	}

	char name[MAX_NAME_LENGTH], key[32];
	float position[3], angles[3];
	GetCmdArgString(name, sizeof(name));
	StripQuotes(name);
	TrimString(name);
	int lane = StringToInt(name);
	if (strlen(name) == 1 && lane >= 1 && lane <= LANES)
	{
		for (int pin = 1; pin <= PINS; pin++)
		{
			int stands = Pins_Client(lane, pin);
			if (stands == 0 || !IsPlayerAlive(stands))
			{
				PrintToConsole(client, "// Pin#%i is not up: sm_teleport Pin#%i", (lane - 1) * PINS + pin, (lane - 1) * PINS + pin);
				continue;
			}
			GetClientAbsOrigin(stands, position);
			FormatEx(key, sizeof(key), "lane%i_pin%ipos", lane, pin);
			PrintLines(client, key, position);
		}
		ReplyToCommand(client, "[SM] The pins of lane %i are in your console.", lane);
		return Plugin_Handled;
	}

	int target = name[0] == '\0' ? client : FindByName(name);
	if (target == 0)
	{
		ReplyToCommand(client, "[SM] Nobody here is called %s.", name);
		return Plugin_Handled;
	}
	GetClientAbsOrigin(target, position);
	GetClientEyeAngles(target, angles);
	ReplyToCommand(client, "[SM] %N stands at %f %f %f and looks at %f %f %f.", target, position[0], position[1], position[2],
		angles[0], angles[1], angles[2]);
	return Plugin_Handled;
}

/** Counts the pins that stand on their spot, then hits one of each lane as a ball would. */
public Action Command_PinCheck(int client, int args)
{
	if (!g_bActive || !g_bLanesKnown)
	{
		ReplyToCommand(client, "[SM] This is not a bowling map with an entry in configs/bowling/maps.cfg.");
		return Plugin_Handled;
	}
	for (int lane = 1; lane <= LANES; lane++)
	{
		if (InMatch(lane))
		{
			ReplyToCommand(client, "[SM] Lane %i has a match, try again after it.", lane);
			return Plugin_Handled;
		}
	}

	if (g_bShared && Pins_SlotsFree(true) < PIN_TOTAL + SLOTS_TO_START)
	{
		ReplyToCommand(client, "[SM] The pins need %i free slots, %i are free.", PIN_TOTAL + SLOTS_TO_START, Pins_SlotsFree(true));
		return Plugin_Handled;
	}

	for (int lane = 1; lane <= LANES; lane++)
	{
		Pins_Hold(lane, true);
		int standing = Pins_Rack(lane, true);
		int pin = Pins_Client(lane, 1);
		bool falls;
		if (pin != 0)
		{
			SDKHooks_TakeDamage(pin, 0, 0, 1000.0, DMG_BLAST);
			falls = !IsPlayerAlive(pin);
		}
		LogMessage("Bowling pin check: lane %i has %i of %i pins standing, a hit pin falls: %s.", lane, standing, PINS, falls ? "yes" : "no");
		Pins_Away(lane);
		Pins_Hold(lane, false);
	}
	ReplyToCommand(client, "[SM] Pin check done, see the server log.");
	return Plugin_Handled;
}
