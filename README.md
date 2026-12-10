# Match Predictor

An Android app for football bets in 8 European leagues. For each match, the app makes its own bets from statistics, you add your bet, and you choose one bet together. The day after, the app checks the results and compares the app, you and the bets you chose together.

## Download

The newest version is always here:

**https://github.com/caryoute-ux/match-predictor/releases/latest/download/match-predictor.apk**

Every push to `main` builds a new APK with GitHub Actions and publishes it as a Release.

## First start

1. Install the APK. The first time, Android asks you to allow "install unknown apps" for your browser.
2. Open **Settings** and add:
   - a free key from [football-data.org](https://www.football-data.org/client/register)
   - your DeepSeek API key
   - a free odds key from [oddspapi.io](https://oddspapi.io) (250 requests a month, 1xBet odds included)
3. Go to **Matches** and pull down to refresh.

Keys stay only on your phone.

## How the predictions work

- **Data:** finished matches of the current season from football-data.org (free plan: Premier League, LaLiga, Serie A, Bundesliga, Ligue 1, Champions League, Eredivisie, Primeira Liga).
- **Expected goals:** each team's goals scored and conceded at home and away, compared with the league average (75%), plus the last 6 games (25%). Teams with few games are moved toward the average.
- **Chances:** a Poisson model turns expected goals into chances for every bet: win, double chance, totals, team totals, European handicap, both teams score and goal in both halves.
- **Bookmaker odds:** 1xBet odds for every pick from OddsPapi, updated every 8 hours (about 2 requests). The margin is removed, and the same Poisson model finds the expected goals hidden in the odds.
- **Mix:** expected goals = 65% bookmaker + 35% statistics at the start. After 30 finished matches with odds, the app learns the best mix by itself (log-loss).
- **My bets:** the safest pick with odds inside your range (default 1.20–2.20) and fair value, plus one pick with bigger odds (1.50 or more) and the best value (chance × odds − 1).
- **Best decision:** mixes my chance with your % (25% at the start, learned after 20 bets), then looks for the best value. DeepSeek gives its opinion.
- **Odds movement:** the app keeps the first odds it saw and, after the match, the last odds before kick-off (free history). It learns if our odds beat the closing odds.
- **AI (DeepSeek):** explains the bets, chats with you and rates how much it agrees. It gets only the numbers and news headlines from BBC Sport, ESPN, Sky Sports and The Guardian, and it is told never to invent news.

## Project

- `lib/markets.dart`: the chances for each bet, and checking if a bet won
- `lib/odds.dart`: OddsPapi client and mapping of bookmaker markets
- `lib/model.dart`: odds fit, bet choice, best decision, learning
- `lib/api.dart`: football data, news feeds, DeepSeek, expected goals
- `lib/store.dart`: app state, saving, results, AI prompts, history
- `lib/screens/`: Matches (calendar), team page, Bets (Utayac / You / Combo / High stake), Agent (free, math only), Utayac chat, Odds Lab, Settings
- `lib/apifootball.dart`: API-Football key test, injuries, top scorers and the missing-players study
- `lib/insight.dart`: team details, table, what is at stake, danger, old seasons study (football-data.co.uk), combo math
- `lib/cups.dart`: Europa League and Conference League from ESPN's free scoreboard (no key); old seasons in `assets/cups.json`
- `test/markets_test.dart`: tests for the chances and the bet checks

The signing key `android/app/release.jks` is in the repository on purpose, so every build can install over the previous one without losing data. It only protects updates of this personal app.
