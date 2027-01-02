// Moving a player to the lane and back, and the ball in play.

#define HIDEHUD_HEALTH (1 << 3)
#define LOOSE_CANNON 996
#define STRAY_UNITS 400.0      // the pins are about 900 away

void StripWeapons(int client)
{
	for (int slot = 0; slot <= 5; slot++)
	{
		TF2_RemoveWeaponSlot(client, slot);
	}
}

/** A player who is moved, or loses his weapons, in a taunt is stuck in a T-pose. */
static bool StopTaunt(int client)
{
	if (!TF2_IsPlayerInCondition(client, TFCond_Taunting))
	{
		return false;
	}
	TF2_RemoveCondition(client, TFCond_Taunting);
	return true;
}

static void HoldSomething(int client)
{
	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	for (int slot = 0; slot <= 2 && active == -1; slot++)
	{
		active = GetPlayerWeaponSlot(client, slot);
		if (active != -1)
		{
			EquipPlayerWeapon(client, active);
			SetEntPropEnt(client, Prop_Send, "m_hActiveWeapon", active);
		}
	}
}

static void HealthHud(int client, bool show)
{
	int hide = GetEntProp(client, Prop_Send, "m_iHideHUD");
	SetEntProp(client, Prop_Send, "m_iHideHUD", show ? hide & ~HIDEHUD_HEALTH : hide | HIDEHUD_HEALTH);
}

/** Moves the player to the lane, with one ball. False when he cannot play now, such as without a class. */
bool Turn_Enter(int client, int lane)
{
	if (!IsPlayerAlive(client) && TF2_GetClientTeam(client) > TFTeam_Spectator)
	{
		TF2_RespawnPlayer(client);
	}
	if (!IsPlayerAlive(client))
	{
		return false;
	}

	static const float still[3] = { 0.0, 0.0, 0.0 };
	bool taunting = StopTaunt(client);
	StripWeapons(client);
	TeleportEntity(client, g_vPlay[lane], NULL_VECTOR, still);
	HealthHud(client, false);
	if (!Turn_GiveBall(client, lane))
	{
		return false;
	}
	TF2_AddCondition(client, TFCond_HalloweenCritCandy, TFCondDuration_Infinite); // a pin falls at the first hit
	Hud_MoveEffect(client, true);
	Hud_Frame(client, g_Lane[lane].frame);

	if (taunting)
	{
		char held[64];
		GetClientWeapon(client, held, sizeof(held));
		LogMessage("Bowling: lane %i, %N was taunting when the turn came. Taunt stopped: %s, holds %s.", lane, client,
			TF2_IsPlayerInCondition(client, TFCond_Taunting) ? "no" : "yes", held);
	}
	return true;
}

/** Puts one ball in the player's hands: a Loose Cannon with one shot. */
bool Turn_GiveBall(int client, int lane)
{
	int weapon = EntRefToEntIndex(g_Lane[lane].weapon);
	if (g_Lane[lane].weapon == 0 || weapon == INVALID_ENT_REFERENCE || GetPlayerWeaponSlot(client, 0) != weapon)
	{
		StripWeapons(client);
		weapon = CreateEntityByName("tf_weapon_cannon");
		if (weapon == -1)
		{
			LogError("Bowling: could not make a Loose Cannon for %N.", client);
			return false;
		}
		SetEntProp(weapon, Prop_Send, "m_iItemDefinitionIndex", LOOSE_CANNON);
		SetEntProp(weapon, Prop_Send, "m_iEntityLevel", 10);
		SetEntProp(weapon, Prop_Send, "m_iEntityQuality", 6);
		SetEntProp(weapon, Prop_Send, "m_bInitialized", 1);
		DispatchSpawn(weapon);
		SetEntProp(weapon, Prop_Send, "m_bValidatedAttachedEntity", 1);
		EquipPlayerWeapon(client, weapon);
		SetEntPropEnt(client, Prop_Send, "m_hActiveWeapon", weapon);
		SetEntProp(client, Prop_Send, "m_bDrawViewmodel", 0);
		g_Lane[lane].weapon = EntIndexToEntRef(weapon);
	}
	g_Lane[lane].thrown = false;
	SetEntProp(weapon, Prop_Send, "m_iClip1", 1);
	int ammo = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
	if (ammo >= 0)
	{
		SetEntProp(client, Prop_Send, "m_iAmmo", 0, _, ammo); // no reload
	}
	return true;
}

/** The player has shot his ball. */
bool Turn_BallGone(int lane)
{
	if (g_Lane[lane].thrown)
	{
		return true; // another plugin may have filled the clip again
	}
	int weapon = EntRefToEntIndex(g_Lane[lane].weapon);
	return g_Lane[lane].weapon != 0 && weapon != INVALID_ENT_REFERENCE && GetEntProp(weapon, Prop_Send, "m_iClip1") <= 0;
}

/** A respawn cabinet or another plugin took the ball away. */
bool Turn_BallLost(int lane)
{
	return g_Lane[lane].weapon == 0 || EntRefToEntIndex(g_Lane[lane].weapon) == INVALID_ENT_REFERENCE;
}

public void Frame_BallSpawned(int ref)
{
	if (!g_bActive || EntRefToEntIndex(ref) == INVALID_ENT_REFERENCE)
	{
		return;
	}
	int client = GetEntPropEnt(ref, Prop_Send, "m_hThrower");
	int lane = (client >= 1 && client <= MaxClients) ? Lane_OfBowler(client) : 0;
	if (lane == 0)
	{
		return;
	}
	// One ball at a time, whatever a plugin does to the clip.
	if (g_Lane[lane].thrown)
	{
		RemoveEntity(ref);
		return;
	}
	Turn_TakeBall(lane);
}

/** The player keeps the Loose Cannon, with no ball in it. */
void Turn_TakeBall(int lane)
{
	g_Lane[lane].thrown = true;
	if (!Turn_BallLost(lane))
	{
		SetEntProp(EntRefToEntIndex(g_Lane[lane].weapon), Prop_Send, "m_iClip1", 0);
	}
}

/** bowling_shared: another plugin took the player away in his turn, such as one for AFK players. */
void Turn_KeepOnLane(int client, int lane)
{
	float position[3];
	GetClientAbsOrigin(client, position);
	if (GetVectorDistance(position, g_vPlay[lane]) > STRAY_UNITS)
	{
		static const float still[3] = { 0.0, 0.0, 0.0 };
		TeleportEntity(client, g_vPlay[lane], NULL_VECTOR, still);
	}
}

bool Turn_BallRolls(int client)
{
	int ball = -1;
	while ((ball = FindEntityByClassname(ball, "tf_projectile_pipe")) != -1)
	{
		if (GetEntPropEnt(ball, Prop_Send, "m_hThrower") == client)
		{
			return true;
		}
	}
	return false;
}

/** Moves the player back behind the lane, with his own weapons. */
void Turn_Exit(int lane)
{
	int client = GetClientOfUserId(g_Lane[lane].leaver);
	g_Lane[lane].leaver = 0;
	if (!IsInGame(client))
	{
		return;
	}

	TF2_RemoveCondition(client, TFCond_HalloweenCritCandy);
	HealthHud(client, true);
	SetEntProp(client, Prop_Send, "m_bDrawViewmodel", 1);
	if (!IsPlayerAlive(client))
	{
		return; // he spawns with his weapons
	}
	static const float still[3] = { 0.0, 0.0, 0.0 };
	StopTaunt(client);
	StripWeapons(client);
	TeleportEntity(client, g_vExit[lane], NULL_VECTOR, still);
	TF2_RegeneratePlayer(client);
	HoldSomething(client);
	Hud_MoveEffect(client, false);
}

/** No taunts with the ball in hand. */
public Action Listener_Taunt(int client, const char[] command, int args)
{
	return (g_bActive && IsInGame(client) && Lane_OfBowler(client) != 0) ? Plugin_Handled : Plugin_Continue;
}

/** A taunt that started without the command, such as somebody's group taunt. */
public void TF2_OnConditionAdded(int client, TFCond condition)
{
	if (g_bActive && condition == TFCond_Taunting && Lane_OfBowler(client) != 0)
	{
		TF2_RemoveCondition(client, TFCond_Taunting);
	}
}
