// Ten-pin scoring: a strike is 10 and the next two balls, a spare 10 and the next ball. The best game is 300.
// In the last frame a strike gives two more balls and a spare one more.

void Score_Add(int client, int pins)
{
	if (g_Bowler[client].count < MAX_ROLLS)
	{
		g_Bowler[client].rolls[g_Bowler[client].count++] = pins;
	}
}

/** The score so far. Bonus balls that are not rolled yet count as 0. */
int Score_Of(int client)
{
	int rolls[MAX_ROLLS + 3];
	int count = g_Bowler[client].count;
	for (int i = 0; i < count; i++)
	{
		rolls[i] = g_Bowler[client].rolls[i];
	}

	int score, ball;
	for (int frame = 1; frame <= FRAMES && ball < count; frame++)
	{
		int two = rolls[ball] + rolls[ball + 1];
		if (rolls[ball] == PINS)
		{
			score += two + rolls[ball + 2];
			ball++;
		}
		else
		{
			score += (two == PINS) ? two + rolls[ball + 2] : two;
			ball += 2;
		}
	}
	return score;
}

/**
 * What comes after a ball.
 *
 * @param frame    1 to 10
 * @param balls    balls rolled in this frame, with this one
 * @param allDown  no pin of the rack stands
 * @param bonus    the last frame already had a strike or a spare before this ball
 * @param newRack  set to true when the next ball gets ten new pins
 * @return         the frame has another ball
 */
bool Score_AnotherBall(int frame, int balls, bool allDown, bool bonus, bool &newRack)
{
	newRack = false;
	if (frame < FRAMES)
	{
		return balls == 1 && !allDown;
	}
	newRack = allDown;
	if (balls >= 3)
	{
		return false;
	}
	return balls == 1 || allDown || bonus;
}
