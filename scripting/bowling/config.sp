// configs/bowling/maps.cfg: where the players and the pins of each map stand.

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
		if (kv.JumpToKey("Players"))
		{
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
			g_bLanesKnown = true;
		}
	}
	delete kv;
}
