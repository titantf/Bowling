/**
 * Natives of the TF2 Items Give Weapon plugin (tf2items_giveweapon.smx), which Bowling needs
 * to hand out the Loose Cannon. Kept here so the plugin compiles on its own (CI).
 */

#if defined _tf2items_giveweapon_included
 #endinput
#endif
#define _tf2items_giveweapon_included

/**
 * Gives a weapon to a client.
 *
 * @param client        Client index (alive).
 * @param weaponIndex   Item definition index, or a custom index from tf2items.givecustom.txt.
 * @return              Entity index of the weapon.
 * @error               Invalid or dead client, or unknown weapon index.
 */
native int TF2Items_GiveWeapon(int client, int weaponIndex);

/**
 * Creates a custom weapon index.
 *
 * @param desiredIndex  Index of the new weapon.
 * @param classname     Weapon classname (tf_weapon_*) to base it on.
 * @param weaponIndex   Item definition index to base it on (must match the classname).
 * @param weaponSlot    Slot the weapon goes to.
 * @param weaponQuality Item quality.
 * @param weaponLevel   Item level, 0 to 127.
 * @param weaponAttribs "attribute index ; value ; attribute index ; value".
 * @param weaponAmmo    Ammo given to the slot, -1 for the default.
 * @param weaponModel   World model, empty for the default.
 * @param overwrite     Redefine an index you created before.
 */
native void TF2Items_CreateWeapon(int desiredIndex, const char[] classname, int weaponIndex, int weaponSlot, int weaponQuality, int weaponLevel, const char[] weaponAttribs = "", int weaponAmmo = -1, const char[] weaponModel = "", bool overwrite = false);

/**
 * Checks whether a weapon index exists.
 *
 * @return              True when the weapon index exists.
 */
native bool TF2Items_CheckWeapon(int weaponIndex);

/**
 * Gets the slot of a weapon index.
 *
 * @return              Slot of the weapon.
 * @error               Weapon index does not exist.
 */
native int TF2Items_CheckWeaponSlot(int weaponIndex);

public SharedPlugin __pl_tf2items_giveweapon =
{
	name = "tf2items_giveweapon",
	file = "tf2items_giveweapon.smx",
#if defined REQUIRE_PLUGIN
	required = 1,
#else
	required = 0,
#endif
};

#if !defined REQUIRE_PLUGIN
public void __pl_tf2items_giveweapon_SetNTVOptional()
{
	MarkNativeAsOptional("TF2Items_GiveWeapon");
	MarkNativeAsOptional("TF2Items_CreateWeapon");
	MarkNativeAsOptional("TF2Items_CheckWeapon");
	MarkNativeAsOptional("TF2Items_CheckWeaponSlot");
}
#endif
