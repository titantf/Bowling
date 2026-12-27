// What players type.

void Menus_Start()
{
	RegConsoleCmd("sm_join", Command_Lane, "Pick a lane, or join lane 1 or 2.");
	RegConsoleCmd("sm_lane", Command_Lane, "Pick a lane, or join lane 1 or 2.");
	RegConsoleCmd("sm_lanes", Command_Lane, "Pick a lane, or join lane 1 or 2.");
	RegConsoleCmd("sm_bowl", Command_Lane, "Pick a lane, or join lane 1 or 2.");
	RegConsoleCmd("sm_r", Command_Ready, "Ready: the match starts when everybody on the lane is.");
	RegConsoleCmd("sm_ready", Command_Ready, "Ready: the match starts when everybody on the lane is.");
	RegConsoleCmd("sm_leave", Command_Leave, "Leave your lane.");
	RegConsoleCmd("sm_btop", Command_Top, "The best bowlers of this server.");
	RegConsoleCmd("sm_bscore", Command_Score, "Your own bowling scores.");
	RegConsoleCmd("sm_bhelp", Command_Help, "How bowling works.");
}

public Action Command_Lane(int client, int args)
{
	if (!g_bActive || !IsPlayer(client))
	{
		return Plugin_Continue;
	}
	if (args == 0)
	{
		Menus_Lanes(client);
		return Plugin_Handled;
	}
	int lane = GetCmdArgInt(1);
	if (lane >= 1 && lane <= LANES)
	{
		Lane_Join(client, lane);
	}
	else
	{
		Chat(client, "%t", "Lane number");
	}
	return Plugin_Handled;
}

void Menus_Lanes(int client)
{
	if (IsFakeClient(client))
	{
		return;
	}
	char line[128], state[64];
	Panel panel = new Panel();
	FormatEx(line, sizeof(line), "%T", "Lane menu", client);
	panel.SetTitle(line);
	panel.DrawText(" ");
	for (int lane = 1; lane <= LANES; lane++)
	{
		int count = Lane_Count(lane), max = g_cvMaxPlayers.IntValue;
		FormatEx(state, sizeof(state), "%T", InMatch(lane) ? "Locked" : "Open", client);
		FormatEx(line, sizeof(line), "%T (%i/%i) [%s]", "Lane", client, lane, count, max, state);
		panel.DrawItem(line, count < max && !InMatch(lane) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
	}
	panel.DrawText(" ");
	panel.CurrentKey = 10;
	FormatEx(line, sizeof(line), "%T", "Close", client);
	panel.DrawItem(line, ITEMDRAW_CONTROL);
	panel.Send(client, Handle_Lanes, 30);
	delete panel;
}

public int Handle_Lanes(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_Select && item >= 1 && item <= LANES && g_bActive && IsPlayer(client))
	{
		Lane_Join(client, item);
	}
	return 0;
}

public Action Command_Ready(int client, int args)
{
	if (!g_bActive || !IsPlayer(client))
	{
		return Plugin_Continue;
	}
	int lane = g_Bowler[client].lane;
	if (lane == 0)
	{
		Chat(client, "%t", "Not in a lane");
	}
	else if (g_Lane[lane].state != Lane_Waiting)
	{
		Chat(client, "%t", "Match in progress");
	}
	else if (g_Bowler[client].ready)
	{
		Chat(client, "%t", "Already ready");
	}
	else
	{
		g_Bowler[client].ready = true;
		ChatLane(lane, "%t", "Is ready", client, Lane_Ready(lane), Lane_Count(lane));
	}
	return Plugin_Handled;
}

public Action Command_Leave(int client, int args)
{
	if (!g_bActive || !IsPlayer(client))
	{
		return Plugin_Continue;
	}
	if (g_Bowler[client].lane == 0)
	{
		Chat(client, "%t", "Not in a lane");
	}
	else if (Lane_OfBowler(client) != 0)
	{
		Chat(client, "%t", "Leave after turn");
	}
	else
	{
		Lane_Leave(client);
	}
	return Plugin_Handled;
}

public Action Command_Help(int client, int args)
{
	if (!g_bActive || !IsPlayer(client))
	{
		return Plugin_Continue;
	}
	static const char lines[][] =
	{
		"Help play", "Help frame", "Help strike", "Help spare", "Help last", "Help commands"
	};
	char line[256];
	Panel panel = new Panel();
	FormatEx(line, sizeof(line), "%T", "Help title", client);
	panel.SetTitle(line);
	panel.DrawText(" ");
	for (int i = 0; i < sizeof(lines); i++)
	{
		FormatEx(line, sizeof(line), "%T", lines[i], client);
		panel.DrawText(line);
	}
	panel.DrawText(" ");
	panel.CurrentKey = 10;
	FormatEx(line, sizeof(line), "%T", "Close", client);
	panel.DrawItem(line, ITEMDRAW_CONTROL);
	panel.Send(client, Handle_Nothing, 60);
	delete panel;
	Chat(client, "%t", "Help aim"); // in chat: the panel has no room for another line in every language
	return Plugin_Handled;
}
