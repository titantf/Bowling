// High scores, in a database of SourceMod: the entry "bowling" of configs/databases.cfg (MySQL or SQLite) when it
// is there, else the file addons/sourcemod/data/sqlite/bowling.sq3, which needs no setup.

#define TABLE "bowling_scores"
#define TOP 10

static Database s_hDb;
static bool s_bConnecting;
static bool s_bMySql;
static int s_iRecord;          // the best score of everybody

/** Called at every map start too: a MySQL server that was down when the plugin loaded may be back. */
void Scores_Connect()
{
	if (s_hDb != null || s_bConnecting)
	{
		return;
	}
	s_bConnecting = true;
	if (SQL_CheckConfig("bowling"))
	{
		Database.Connect(Scores_OnConnect, "bowling");
		return;
	}
	char error[256];
	Database db = SQLite_UseDatabase("bowling", error, sizeof(error));
	Scores_OnConnect(db, error, 0);
}

public void Scores_OnConnect(Database db, const char[] error, any data)
{
	if (db == null)
	{
		s_bConnecting = false;
		LogError("Bowling: no database, high scores are off: %s", error);
		return;
	}

	char driver[16];
	db.Driver.GetIdentifier(driver, sizeof(driver));
	s_bMySql = StrEqual(driver, "mysql");
	if (s_bMySql)
	{
		db.SetCharset("utf8mb4");
	}

	Transaction setup = new Transaction();
	setup.AddQuery("CREATE TABLE IF NOT EXISTS " ... TABLE ... " ("
		... "steamid VARCHAR(64) NOT NULL PRIMARY KEY, name VARCHAR(128) NOT NULL, "
		... "best INTEGER NOT NULL DEFAULT 0, best_at INTEGER NOT NULL DEFAULT 0, "
		... "games INTEGER NOT NULL DEFAULT 0, total INTEGER NOT NULL DEFAULT 0, "
		... "strikes INTEGER NOT NULL DEFAULT 0, spares INTEGER NOT NULL DEFAULT 0)");
	setup.AddQuery("DELETE FROM " ... TABLE ... " WHERE steamid LIKE 'BOT%'"); // test games of bots
	setup.AddQuery("SELECT MAX(best) FROM " ... TABLE);
	db.Execute(setup, Scores_OnReady, Scores_OnSetupError, db);
}

public void Scores_OnReady(Database db, any data, int count, DBResultSet[] results, any[] queryData)
{
	s_hDb = data;
	s_bConnecting = false;
	s_iRecord = (results[2] != null && results[2].FetchRow()) ? results[2].FetchInt(0) : 0;
	LogMessage("Bowling: high scores are on (%s), the record is %i.", s_bMySql ? "mysql" : "sqlite", s_iRecord);
}

public void Scores_OnSetupError(Database db, any data, int count, const char[] error, int failed, any[] queryData)
{
	LogError("Bowling: high scores are off: %s", error);
	s_bConnecting = false;
	Database connection = data;
	delete connection;
}

static bool SteamId(int client, char[] id, int maxlen)
{
	if (IsFakeClient(client))
	{
		FormatEx(id, maxlen, "BOT%N", client);
		return true;
	}
	return GetClientAuthId(client, AuthId_SteamID64, id, maxlen);
}

/** Reads the player's best score, to know a new one at the end. */
void Scores_Load(int client)
{
	char id[64], query[256];
	if (s_hDb == null || !SteamId(client, id, sizeof(id)))
	{
		return;
	}
	s_hDb.Format(query, sizeof(query), "SELECT best FROM " ... TABLE ... " WHERE steamid = '%s'", id);
	s_hDb.Query(Scores_OnLoaded, query, GetClientUserId(client));
}

public void Scores_OnLoaded(Database db, DBResultSet results, const char[] error, int userid)
{
	int client = GetClientOfUserId(userid);
	if (results == null)
	{
		LogError("Bowling: cannot read a best score: %s", error);
	}
	else if (client != 0)
	{
		g_iBest[client] = results.FetchRow() ? results.FetchInt(0) : 0;
		if (g_iBest[client] > 0)
		{
			Chat(client, "%t", "Your best", g_iBest[client]);
		}
	}
}

/** Adds a finished game to the database and tells about a new best. Returns whether it is being saved. */
bool Scores_Save(int client)
{
	int score = Score_Of(client);
	char id[64], name[MAX_NAME_LENGTH], query[768];
	if (s_hDb == null || !SteamId(client, id, sizeof(id)))
	{
		return false;
	}
	GetClientName(client, name, sizeof(name));

	Transaction save = new Transaction();
	s_hDb.Format(query, sizeof(query), "INSERT %s INTO " ... TABLE ... " (steamid, name) VALUES ('%s', '%s')",
		s_bMySql ? "IGNORE" : "OR IGNORE", id, name);
	save.AddQuery(query);
	// best_at before best: MySQL sets the columns in this order, and best_at looks at the old best.
	s_hDb.Format(query, sizeof(query), "UPDATE " ... TABLE ... " SET name = '%s', "
		... "best_at = CASE WHEN best < %i THEN %i ELSE best_at END, best = CASE WHEN best < %i THEN %i ELSE best END, "
		... "games = games + 1, total = total + %i, strikes = strikes + %i, spares = spares + %i WHERE steamid = '%s'",
		name, score, GetTime(), score, score, score, g_Bowler[client].strikes, g_Bowler[client].spares, id);
	save.AddQuery(query);
	s_hDb.Execute(save, Scores_OnSaved, Scores_OnSaveError, score);

	if (g_iBest[client] >= 0 && score > g_iBest[client])
	{
		Chat(client, "%t", "New best", score);
	}
	if (score > s_iRecord)
	{
		s_iRecord = score;
		ChatAll("%t", "New record", client, score);
	}
	return true;
}

public void Scores_OnSaved(Database db, any score, int count, DBResultSet[] results, any[] queryData)
{
	LogMessage("Bowling: a score of %i is in the database.", score);
}

public void Scores_OnSaveError(Database db, any score, int count, const char[] error, int failed, any[] queryData)
{
	LogError("Bowling: a score of %i was not saved: %s", score, error);
}

/** !bscore: the player's own numbers. */
public Action Command_Score(int client, int args)
{
	if (!g_bActive || !IsPlayer(client))
	{
		return Plugin_Continue;
	}
	char id[64], query[512];
	if (s_hDb == null || !SteamId(client, id, sizeof(id)))
	{
		Chat(client, "%t", "Scores off");
		return Plugin_Handled;
	}
	s_hDb.Format(query, sizeof(query), "SELECT a.best, a.games, a.total, a.strikes, a.spares, "
		... "(SELECT COUNT(*) FROM " ... TABLE ... " b WHERE b.best > a.best) + 1 FROM " ... TABLE ... " a WHERE a.steamid = '%s'", id);
	s_hDb.Query(Scores_OnScore, query, GetClientUserId(client));
	return Plugin_Handled;
}

public void Scores_OnScore(Database db, DBResultSet results, const char[] error, int userid)
{
	int client = GetClientOfUserId(userid);
	if (results == null)
	{
		LogError("Bowling: cannot read the scores: %s", error);
		return;
	}
	if (!IsInGame(client))
	{
		return;
	}
	if (!results.FetchRow() || results.FetchInt(1) == 0)
	{
		Chat(client, "%t", "No games yet");
		return;
	}

	int games = results.FetchInt(1);
	char line[128];
	Panel panel = new Panel();
	SetGlobalTransTarget(client);
	FormatEx(line, sizeof(line), "%t", "Score title");
	panel.SetTitle(line);
	panel.DrawText(" ");
	FormatEx(line, sizeof(line), "%t", "Score best", results.FetchInt(0), results.FetchInt(5));
	panel.DrawText(line);
	FormatEx(line, sizeof(line), "%t", "Score games", games, results.FetchInt(2) / games);
	panel.DrawText(line);
	FormatEx(line, sizeof(line), "%t", "Score marks", results.FetchInt(3), results.FetchInt(4));
	panel.DrawText(line);
	panel.DrawText(" ");
	panel.CurrentKey = 10;
	FormatEx(line, sizeof(line), "%t", "Close");
	panel.DrawItem(line, ITEMDRAW_CONTROL);
	panel.Send(client, Handle_Nothing, 30);
	delete panel;
}

/** !btop: the best ten of the server. */
public Action Command_Top(int client, int args)
{
	if (!g_bActive || !IsPlayer(client))
	{
		return Plugin_Continue;
	}
	if (s_hDb == null)
	{
		Chat(client, "%t", "Scores off");
		return Plugin_Handled;
	}
	char query[256];
	FormatEx(query, sizeof(query), "SELECT name, best FROM " ... TABLE ... " WHERE games > 0 ORDER BY best DESC, best_at ASC LIMIT %i", TOP);
	s_hDb.Query(Scores_OnTop, query, GetClientUserId(client));
	return Plugin_Handled;
}

public void Scores_OnTop(Database db, DBResultSet results, const char[] error, int userid)
{
	int client = GetClientOfUserId(userid);
	if (results == null)
	{
		LogError("Bowling: cannot read the top list: %s", error);
		return;
	}
	if (!IsInGame(client))
	{
		return;
	}
	if (results.RowCount == 0)
	{
		Chat(client, "%t", "No games yet");
		return;
	}

	char line[192], name[128];
	Panel panel = new Panel();
	SetGlobalTransTarget(client);
	FormatEx(line, sizeof(line), "%t", "Top title");
	panel.SetTitle(line);
	panel.DrawText(" ");
	for (int rank = 1; results.FetchRow(); rank++)
	{
		results.FetchString(0, name, sizeof(name));
		FormatEx(line, sizeof(line), "%i. %s - %i", rank, name, results.FetchInt(1));
		panel.DrawText(line);
	}
	panel.DrawText(" ");
	panel.CurrentKey = 10;
	FormatEx(line, sizeof(line), "%t", "Close");
	panel.DrawItem(line, ITEMDRAW_CONTROL);
	panel.Send(client, Handle_Nothing, 30);
	delete panel;
}

public int Handle_Nothing(Menu menu, MenuAction action, int client, int item)
{
	return 0;
}
