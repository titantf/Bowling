// The scoreboard on the right, the countdown, notices and sounds.

#define SOUND_ROLL "bowling/roll.wav"
#define SOUND_HIT "bowling/hit.wav"
#define SOUND_TO_LANE "weapons/teleporter_receive.wav"
#define SOUND_FROM_LANE "weapons/teleporter_send.wav"
#define SOUND_START "vo/announcer_am_gamestarting04.mp3"
#define SOUND_CROWD "passtime/crowd_cheer.wav"

static const char s_sCheers[][] =
{
	"ambient_mp3/bumper_car_cheer1.mp3", "ambient_mp3/bumper_car_cheer2.mp3", "ambient_mp3/bumper_car_cheer3.mp3"
};
static const int s_iSpoken[] = { 1, 2, 3, 4, 5, 10 };   // seconds the announcer says

static Handle s_hMain;         // countdown, frame number, result
static Handle s_hScore;
static Handle s_hBalls;
static Handle s_hNotice;

void Hud_Start()
{
	s_hMain = CreateHudSynchronizer();
	s_hScore = CreateHudSynchronizer();
	s_hBalls = CreateHudSynchronizer();
	s_hNotice = CreateHudSynchronizer();
}

void Hud_Precache()
{
	AddFileToDownloadsTable("sound/" ... SOUND_ROLL);
	AddFileToDownloadsTable("sound/" ... SOUND_HIT);
	PrecacheSound(SOUND_ROLL, true);
	PrecacheSound(SOUND_HIT, true);
	PrecacheSound(SOUND_TO_LANE, true);
	PrecacheSound(SOUND_FROM_LANE, true);
	PrecacheSound(SOUND_START, true);
	PrecacheSound(SOUND_CROWD, true);
	for (int i = 0; i < sizeof(s_sCheers); i++)
	{
		PrecacheSound(s_sCheers[i], true);
	}
	char sound[PLATFORM_MAX_PATH];
	for (int i = 0; i < sizeof(s_iSpoken); i++)
	{
		FormatEx(sound, sizeof(sound), "vo/announcer_begins_%isec.mp3", s_iSpoken[i]);
		PrecacheSound(sound, true);
	}
}

/** A person who can see the HUD now: the game's scoreboard is closed. */
static bool CanSee(int client)
{
	return IsInGame(client) && !IsFakeClient(client) && !(GetClientButtons(client) & IN_SCORE);
}

void Hud_EverySecond()
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!CanSee(client))
		{
			continue;
		}
		int lane = g_Bowler[client].lane;
		if (lane == 0)
		{
			if (!g_bShared) // it would cover what other plugins show there
			{
				Hud_Lanes(client);
			}
		}
		else if (g_Lane[lane].state == Lane_Waiting)
		{
			Hud_Waiting(client, lane);
		}
		else if (InMatch(lane))
		{
			Hud_Board(client, lane);
		}
	}
}

/** For somebody who is not on a lane: which lanes are free. */
static void Hud_Lanes(int client)
{
	char text[HINT_SIZE], state[32];
	for (int lane = 1; lane <= LANES; lane++)
	{
		FormatEx(state, sizeof(state), "%T", InMatch(lane) ? "Locked" : "Open", client);
		Format(text, sizeof(text), "%s%s%T\n%i/%i (%s)", text, lane == 1 ? "" : "\n \n", "Lane", client, lane,
			Lane_Count(lane), g_cvMaxPlayers.IntValue, state);
	}
	Hint(client, text);
}

static void Hud_Waiting(int client, int lane)
{
	int left = RoundToCeil(g_Lane[lane].until - GetGameTime());
	SetHudTextParams(-1.0, 0.15, 1.2, 255, 255, 255, 255);
	ShowSyncHudText(client, s_hMain, "\n \n%T\n \n%T\n \n \n \n \n \n%T", "Lane", client, lane,
		"Waiting", client, left > 0 ? left : 0, "Waiting help", client, g_cvMaxPlayers.IntValue);

	char text[HINT_SIZE], name[20];
	for (int other = 1; other <= MaxClients; other++)
	{
		if (g_Bowler[other].lane == lane)
		{
			ShortName(other, name, sizeof(name));
			Format(text, sizeof(text), "%s%s%s\n", text, name, g_Bowler[other].ready ? " ✔" : "");
		}
	}
	Format(text, sizeof(text), "%s \n!r - %T\n!leave - %T", text, "Ready", client, "Leave", client);
	Hint(client, text);
}

static void Hud_Board(int client, int lane)
{
	char text[HINT_SIZE], name[20];
	int bowler = GetClientOfUserId(g_Lane[lane].bowler);
	bool playing = bowler != 0 && Lane_OfBowler(bowler) == lane;

	FormatEx(text, sizeof(text), "%T\n", "Lane", client, lane);
	if (playing && g_Lane[lane].state == Lane_Aim)
	{
		int left = RoundToCeil(g_Lane[lane].until - GetGameTime());
		ShortName(bowler, name, sizeof(name));
		Format(text, sizeof(text), "%s%s (0:%02i)\n \n", text, name, left > 0 ? left : 0);
	}
	else
	{
		StrCat(text, sizeof(text), " \n \n");
	}

	int frame = g_Lane[lane].frame > FRAMES ? FRAMES : g_Lane[lane].frame;
	Format(text, sizeof(text), "%s%T\n", text, "Frame of", client, frame, FRAMES);
	for (int i = 1; i <= frame; i++)
	{
		StrCat(text, sizeof(text), "▬");
	}
	StrCat(text, sizeof(text), "\n \n");

	for (int other = 1; other <= MaxClients; other++)
	{
		if (g_Bowler[other].lane == lane)
		{
			ShortName(other, name, sizeof(name));
			Format(text, sizeof(text), "%s%s - %i\n", text, name, Score_Of(other));
		}
	}
	Hint(client, text);

	SetHudTextParams(0.02, 0.02, 1.2, 255, 255, 255, 255);
	ShowSyncHudText(client, s_hScore, "%T", "Score", client, Score_Of(client));

	if (client == bowler && playing)
	{
		Hud_Balls(client, lane);
	}
}

void Hud_Balls(int client, int lane)
{
	int left = Lane_BallsLeft(lane);
	SetHudTextParams(-1.0, 0.58, 1.2, 255, 255, 255, 255);
	ShowSyncHudText(client, s_hBalls, "%T", "Balls left", client, left);
}

void Hud_Frame(int client, int frame)
{
	SetHudTextParams(-1.0, 0.1, 5.0, 255, 255, 255, 255);
	ShowSyncHudText(client, s_hMain, "%T", "Frame", client, frame);
}

/** One second of the countdown to the match, with the announcer. */
void Hud_Countdown(int lane, int second)
{
	char sound[PLATFORM_MAX_PATH];
	if (second == 0)
	{
		sound = SOUND_START;
	}
	for (int i = 0; i < sizeof(s_iSpoken); i++)
	{
		if (s_iSpoken[i] == second)
		{
			FormatEx(sound, sizeof(sound), "vo/announcer_begins_%isec.mp3", second);
		}
	}

	SetHudTextParams(-1.0, 0.19, 1.2, 255, 255, 255, 255);
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Bowler[client].lane == lane && CanSee(client))
		{
			ShowSyncHudText(client, s_hMain, "%i", second);
			if (sound[0] != '\0')
			{
				EmitSoundToClient(client, sound);
			}
		}
	}
}

/** Everybody hears of a strike or a spare. */
void Hud_Mark(int bowler, bool strike)
{
	ChatAll("%t", strike ? "Strike chat" : "Spare chat", bowler);
	EmitSoundToClient(bowler, SOUND_CROWD);
	EmitSoundToAll(SOUND_CROWD, bowler);

	SetHudTextParamsEx(-1.0, 0.15, 5.0, { 255, 255, 255, 255 }, { 0, 0, 0, 0 }, 2, 0.1, 0.1, 0.1);
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsInGame(client) || IsFakeClient(client))
		{
			continue;
		}
		if (client == bowler)
		{
			ShowSyncHudText(client, s_hNotice, "%T", strike ? "Strike" : "Spare", client);
		}
		else
		{
			ShowSyncHudText(client, s_hNotice, "%T", strike ? "Strike other" : "Spare other", client, bowler);
		}
	}
}

void Hud_PinSounds(int pin)
{
	EmitSoundToAll(SOUND_HIT, pin);
	int cheer = GetRandomInt(0, sizeof(s_sCheers) - 1);
	for (int i = 0; i < 3; i++) // three times: the cheer is a quiet file
	{
		EmitSoundToAll(s_sCheers[cheer], pin);
	}
}

void Hud_MoveEffect(int client, bool toLane)
{
	EmitSoundToAll(toLane ? SOUND_TO_LANE : SOUND_FROM_LANE, client);
	EmitSoundToAll(toLane ? SOUND_TO_LANE : SOUND_FROM_LANE, client);
	Particle(client, toLane ? "teleportedin_blue" : "teleported_blue");
}

/** The result of a match: the players of the lane, best first. */
void Hud_Result(int lane, const int[] order, int count)
{
	ChatAll("%t", "Match over", lane);
	for (int i = 0; i < count && i < 3; i++)
	{
		ChatAll("{white}%i. {orange}%N{white} - %i", i + 1, order[i], Score_Of(order[i]));
	}

	char text[HINT_SIZE], name[24];
	for (int i = 0; i < count; i++)
	{
		ShortName(order[i], name, sizeof(name));
		Format(text, sizeof(text), "%s#%i  %s - %i\n \n", text, i + 1, name, Score_Of(order[i]));
	}
	for (int i = 0; i < count; i++)
	{
		if (!IsFakeClient(order[i]))
		{
			SetHudTextParams(-1.0, 0.19, 15.0, 255, 255, 255, 255);
			ShowSyncHudText(order[i], s_hMain, "%s", text);
			EmitSoundToClient(order[i], SOUND_CROWD);
		}
		EmitSoundToAll(SOUND_CROWD, order[i]);
		Particle(order[i], "bday_confetti");
	}
}

static void Particle(int client, const char[] effect)
{
	int particle = CreateEntityByName("info_particle_system");
	if (particle == -1)
	{
		return;
	}
	float position[3];
	GetClientAbsOrigin(client, position);
	position[2] += 25.0;
	TeleportEntity(particle, position);
	DispatchKeyValue(particle, "effect_name", effect);
	DispatchSpawn(particle);
	SetVariantString("!activator");
	AcceptEntityInput(particle, "SetParent", client);
	ActivateEntity(particle);
	AcceptEntityInput(particle, "Start");
	CreateTimer(3.0, Timer_KillEntity, EntIndexToEntRef(particle), TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_KillEntity(Handle timer, int ref)
{
	if (EntRefToEntIndex(ref) != INVALID_ENT_REFERENCE)
	{
		RemoveEntity(ref);
	}
	return Plugin_Stop;
}

/** The Loose Cannon sounds like a rolling ball on a lane; nobody screams when a pin falls. */
public Action Hook_Sound(int clients[MAXPLAYERS], int &numClients, char sample[PLATFORM_MAX_PATH], int &entity, int &channel,
	float &volume, int &level, int &pitch, int &flags, char soundEntry[PLATFORM_MAX_PATH], int &seed)
{
	if (!g_bActive)
	{
		return Plugin_Continue;
	}
	if (StrContains(sample, "loose_cannon_shoot", false) != -1)
	{
		int owner = entity; // the player or his weapon
		if (owner > MaxClients && IsValidEntity(owner) && HasEntProp(owner, Prop_Send, "m_hOwnerEntity"))
		{
			owner = GetEntPropEnt(owner, Prop_Send, "m_hOwnerEntity");
		}
		if (owner >= 1 && owner <= MaxClients && Lane_OfBowler(owner) != 0)
		{
			sample = SOUND_ROLL;
			return Plugin_Changed;
		}
	}
	if (g_bShared && (entity < 1 || entity > MaxClients || !IsPin(entity)))
	{
		return Plugin_Continue;
	}
	return StrContains(sample, "pain", false) != -1 ? Plugin_Stop : Plugin_Continue;
}
