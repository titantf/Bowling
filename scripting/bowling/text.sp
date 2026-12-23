// Chat and hint texts. Every text is a phrase of translations/bowling.phrases.txt, in the language of the
// player who reads it. A phrase may use these colours.

static const char s_sColours[][][] =
{
	{ "{white}", "\x07FFFFFF" },
	{ "{player}", "\x075885A2" },
	{ "{orange}", "\x07CF6A32" },
	{ "{gold}", "\x07FFD700" },
	{ "{green}", "\x07ADFF2F" },
	{ "{red}", "\x07FF4040" }
};

static void Colour(char[] text, int maxlen)
{
	for (int i = 0; i < sizeof(s_sColours); i++)
	{
		ReplaceString(text, maxlen, s_sColours[i][0], s_sColours[i][1]);
	}
}

void Chat(int client, const char[] format, any ...)
{
	if (!IsInGame(client) || IsFakeClient(client))
	{
		return;
	}
	char text[254];
	SetGlobalTransTarget(client);
	VFormat(text, sizeof(text), format, 3);
	Colour(text, sizeof(text));
	PrintToChat(client, "\x01%s", text);
}

void ChatAll(const char[] format, any ...)
{
	char text[254];
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsInGame(client) && !IsFakeClient(client))
		{
			SetGlobalTransTarget(client);
			VFormat(text, sizeof(text), format, 2);
			Colour(text, sizeof(text));
			PrintToChat(client, "\x01%s", text);
		}
	}
}

void ChatLane(int lane, const char[] format, any ...)
{
	char text[254];
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_Bowler[client].lane == lane && IsInGame(client) && !IsFakeClient(client))
		{
			SetGlobalTransTarget(client);
			VFormat(text, sizeof(text), format, 3);
			Colour(text, sizeof(text));
			PrintToChat(client, "\x01%s", text);
		}
	}
}

/**
 * The text on the right side of the screen. The game takes at most 255 bytes in one message and ends the map on a
 * longer one, so callers build it in HINT_SIZE bytes.
 */
#define HINT_SIZE 240

void Hint(int client, const char[] text)
{
	Handle message = StartMessageOne("KeyHintText", client);
	if (message == null)
	{
		return;
	}
	BfWriteByte(message, 1);
	BfWriteString(message, text);
	EndMessage();
}

/** A name short enough for six of them in one hint. Never cuts a letter of several bytes in two. */
void ShortName(int client, char[] name, int maxlen)
{
	char full[MAX_NAME_LENGTH];
	GetClientName(client, full, sizeof(full));
	int length = strlen(full);
	if (length > maxlen - 1)
	{
		length = maxlen - 1;
		while (length > 0 && (full[length] & 0xC0) == 0x80)
		{
			length--;
		}
		full[length] = '\0';
	}
	strcopy(name, maxlen, full);
}
