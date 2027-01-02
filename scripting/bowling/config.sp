// configs/bowling/maps.cfg: where the players and the pins of each map stand.
// cfg/sourcemod/bowling.cfg: the settings.

#define SETTINGS "cfg/sourcemod/bowling.cfg"

bool g_bLanesKnown;            // the map is in the config
float g_vPlay[LANES + 1][3];
float g_vExit[LANES + 1][3];
float g_vPinAngles[LANES + 1][3];
float g_vPin[LANES + 1][PINS + 1][3];

bool Config_IsBowlingMap()
{
	char map[PLATFORM_MAX_PATH], name[PLATFORM_MAX_PATH];
	GetCurrentMap(map, sizeof(map));
	GetMapDisplayName(map, name, sizeof(name)); // without workshop/ and the Workshop number
	return StrContains(name, "bowl_", false) == 0 || StrContains(name, "bowling_", false) == 0;
}

static void ReadVector(KeyValues kv, const char[] key, float vec[3])
{
	static const char axes[] = "xyz";
	char full[64];
	for (int i = 0; i < 3; i++)
	{
		FormatEx(full, sizeof(full), "%s_%c", key, axes[i]);
		vec[i] = kv.GetFloat(full);
	}
}

void Config_Load()
{
	g_bLanesKnown = false;

	char path[PLATFORM_MAX_PATH], full[PLATFORM_MAX_PATH], map[PLATFORM_MAX_PATH], key[64];
	BuildPath(Path_SM, path, sizeof(path), "configs/bowling/maps.cfg");
	GetCurrentMap(full, sizeof(full));
	GetMapDisplayName(full, map, sizeof(map));

	KeyValues kv = new KeyValues("Bowling");
	if (!kv.ImportFromFile(path))
	{
		LogError("Bowling: cannot read %s.", path);
	}
	else if (!kv.JumpToKey(map))
	{
		LogError("Bowling: %s is not in configs/bowling/maps.cfg, so nobody can bowl here.", map);
	}
	else
	{
		bool players;
		if (kv.JumpToKey("Players"))
		{
			players = true;
			for (int lane = 1; lane <= LANES; lane++)
			{
				FormatEx(key, sizeof(key), "lane%i_playingpos", lane);
				ReadVector(kv, key, g_vPlay[lane]);
				FormatEx(key, sizeof(key), "lane%i_exitpos", lane);
				ReadVector(kv, key, g_vExit[lane]);
			}
			kv.GoBack();
		}
		if (kv.JumpToKey("Pins"))
		{
			for (int lane = 1; lane <= LANES; lane++)
			{
				FormatEx(key, sizeof(key), "lane%i_anglepos", lane);
				ReadVector(kv, key, g_vPinAngles[lane]);
				for (int pin = 1; pin <= PINS; pin++)
				{
					FormatEx(key, sizeof(key), "lane%i_pin%ipos", lane, pin);
					ReadVector(kv, key, g_vPin[lane][pin]);
				}
			}
			g_bLanesKnown = players;
		}
		if (!g_bLanesKnown)
		{
			LogError("Bowling: %s has no Players or no Pins in configs/bowling/maps.cfg, so nobody can bowl here.", map);
		}
	}
	delete kv;
}

/**
 * Writes a file with every setting when there is none. Its lines are comments: it runs after server.cfg, so values in
 * it would undo the bowling_ lines that a server has there.
 */
void Config_WriteSettings()
{
	static const char names[][] =
	{
		"bowling_maxplayers", "bowling_wfp_time", "bowling_countdown", "bowling_next_time", "bowling_roll_time",
		"bowling_inactive_strikes", "bowling_pin_health", "bowling_shared", "bowling_free_slots", "bowling_bots"
	};
	if (FileExists(SETTINGS))
	{
		return;
	}
	File file = OpenFile(SETTINGS, "w");
	if (file == null)
	{
		LogMessage("Bowling: cannot write %s, the settings still work in server.cfg.", SETTINGS);
		return;
	}
	file.WriteLine("// The settings of Bowling, with their defaults.");
	file.WriteLine("// To change one, take the // in front of it away. It then counts more than the same line in server.cfg.");
	char value[32], about[512];
	for (int i = 0; i < sizeof(names); i++)
	{
		ConVar setting = FindConVar(names[i]);
		setting.GetDefault(value, sizeof(value));
		setting.GetDescription(about, sizeof(about));
		file.WriteLine("");
		file.WriteLine("// %s", about);
		file.WriteLine("//%s \"%s\"", names[i], value);
	}
	delete file;
}
