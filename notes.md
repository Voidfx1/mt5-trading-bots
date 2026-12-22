# Project notes

A short record of everything we have **decided** for these bots, and what is
still **left to do**. The README explains things in detail; this file is the
quick summary.

**Keep it up to date:** whenever we decide something new, it is added here
(in the right section, plus one line in the [Decision log](#decision-log)).
CLAUDE.md tells every Claude session to do this.

*Last updated: 22 December 2026*

---

## 1. Rules that never change

These are in [CLAUDE.md](CLAUDE.md) and are built into every bot.

- **Demo only.** A bot refuses to trade a real-money account unless
  `AllowLiveTrading = true`. The default is `false`.
- **Risk 1% per trade.** The lot size is worked out so that hitting the stop
  loss loses about 1% of the balance, rounded *down*. If even the smallest lot
  would risk more, the trade is skipped.
- **One trade at a time per symbol.** No martingale, no grid, no adding to
  losing trades, no bigger lot after a loss.
- **Daily loss limit 3%.** Once the whole account is down 3% in a day, no new
  trades until the next day.
- **Stop loss sent with every order**, never added afterwards. It may only be
  moved in the trade's favour (break-even, trailing), never further away or
  removed.
- **Take profit** is sent with the order too, *unless* the bot closes its
  trades by its own exit rule (Breakout, IndexDip). A take profit that was set
  is never removed.
- **Notifications.** Every trade opened or closed and every signal skipped goes
  to the Experts log and, if switched on, to the phone.

## 2. How we work

- **Comments** in plain English, explaining *why* as well as *what*. No
  unexplained jargon.
- **Build:** compile in MetaEditor until it shows **0 errors, 0 warnings**.
- **Not stored in git:** compiled bots (`.ex5`), tester reports (`.htm`,
  `.png`, `.xml`, `.csv`) and downloaded price data. They can be rebuilt.
- **No personal details** (account numbers, passwords) in this folder.

## 3. How we test

- **Settings are fixed before a test** (IndexDip, Breakout, and MyBot's gold
  test). Testing many settings and keeping the best one mostly finds luck.
- **Two periods:** one to *choose* settings, a separate one kept back to
  *check* them, run once.
- **Pass rules** (fixed before testing IndexDip and Breakout). A test passes
  only if it:
  1. makes a profit,
  2. has a profit factor of 1.2 or higher,
  3. has at least 30 trades,
  4. has a biggest drop under 25%.
- **Test setup:** MT5 Strategy Tester, Exness demo price history,
  "1 minute OHLC", leverage 1:100, 1% risk.
  - Start money: $1,000 for EURUSD; $10,000 for gold, indices and PlanTrader.
    (At $1,000 even 0.01 lots of gold risks more than 1%.)
- **Long-history tests** (index prices from Yahoo Finance, loaded as custom
  symbols) run in a **separate copy of MT5**, never the live one.
- **PlanTrader tests** run on PLANTEST, a made-up market with gold's trading
  conditions, in a separate MT5 copy.

## 4. Broker and account

- **Exness demo, Standard account.** Symbol names end in `m` (`EURUSDm`,
  `XAUUSDm`, `US500m`, ...). No commission; the cost is in the spread.
- It is a **hedging** account (can hold several positions on one symbol).
  PlanTrader needs this.
- Phone notifications use the **MetaQuotes ID** from the MT5 phone app
  (MT5 on the PC: Tools → Options → Notifications).
- **Demo balance: $10,000** (set in December 2026). Before that, trades
  opened by hand on BTCUSDm (14 Dec) had taken it from $393.91 to $140.78,
  too small for the 1% rule: even 0.01 lots risked more than 1% on most
  pairs, so the bots skipped nearly every signal.

## 5. The bots

Every bot has the same safety inputs: `AllowLiveTrading` false, `RiskPercent`
1.0, `DailyLossLimitPercent` 3.0, `EnablePushNotifications` true,
`RetrySeconds` 60 (retry when the market is closed).

### MyBot (v1.24): 20/50 EMA crossover, any timeframe

**Status: no reliable edge. Kept on demo for learning. Testing new settings
was stopped on purpose** (more searching mainly finds settings that look good
by luck).

| Setting | Default | Why |
|---|---|---|
| FastEMAPeriod / SlowEMAPeriod | 20 / 50 | Core strategy, never changed |
| ATRPeriod / ATRMultiplier | 14 / 1.5 | Stop loss = 1.5 × ATR(14) |
| RewardRatio | 2.0 | Take profit = 2 × stop distance |
| TrendEMAPeriod | 200 | Reduced losses in both EURUSD periods |
| UseTradingHours | **false**: trades 24 hours a day | Owner's choice (14 Dec). The tests found fewer losses with it on (07:00–20:00); set it to true to bring the limit back |
| ADXMinimum | 0 (off) | Didn't help EURUSD |
| BreakevenAtR / BreakevenLockR | 1.0 / 0.1 | Kept because it was asked for; its effect was mixed |
| TrailingATRMultiplier | 0 (off) | Didn't help |
| MagicNumber | 20261123 | |

- These defaults were chosen on **EURUSD H1**, with trading hours **on**
  (they were switched off afterwards, see above). That test wasn't fully clean
  (2026 also helped choose). Whole period 2024–Nov 2026: +$15.87, profit factor
  1.02, i.e. break-even.
- **Gold H1** (clean test): the settings chosen on 2024–2025 (trend 200, ADX
  15, hours on, no break-even) lost money on 2026 (profit factor 0.68).
  Conclusion: they were a fit to the past. They are **not** MyBot's defaults.
- It can run on several charts at once, one per pair. A shared lock stops two
  copies on the same pair opening trades at the same moment.
- **Says why it opened a trade** (since 1.24): the `OPENED` message ends with
  `why:` and the main reason (for example "20 EMA crossed above 50 EMA on H1,
  price above 200 EMA (uptrend)"), so it reaches the phone. The Experts log
  also gets the same reason with the numbers, and how the stop loss, take
  profit and lot size were worked out. Messages only: the trading rules are
  unchanged, so the demo test carries on.

### Breakout (v1.01): strategy A, daily candles

**Status: tested on six markets and FAILED the pass rules. Kept as finished;
no further work planned.**

- Buy when a day closes above the 20-day high; sell when it closes below the
  20-day low. Exit when a day closes beyond the 10-day low/high the other way.
- Stop loss 2 × ATR(20), never moved. No take profit (exit rule instead).
- `Markets` input: empty = this chart only, or a comma-separated list to trade
  several markets from one chart.
- Tested markets: EURUSDm, USDJPYm, AUDUSDm, XAUUSDm, USOILm, US500m, each on
  its own and all six together, before 2023 and 2023–today.
- MagicNumber 20261201.

### IndexDip (v1.01): strategy B, daily candles, buys only

**Status: the only strategy that has shown an edge, but a small one.**

- Buy when the day closes above the 200-day SMA **and** RSI(2) is below 10.
  Sell when a day closes above the 5-day SMA.
- Stop loss 3 × ATR(14). No take profit (exit rule instead).
- Settings fixed before any test and **never tuned**.
- MagicNumber 20261202.
- Results, 2000–2022 (Yahoo history):
  - **Passed** on the S&P 500, Nasdaq 100 and Dow Jones (about 0.4–0.7% a year).
  - **Failed** on the DAX (lost money).
  - The three US indices move together, so this is closer to one pass than three.
- **Exness 2023–Nov 2026:** profitable, but only 24 trades (30 needed), so the
  two-period rule is **not met yet**.

### PlanTrader (v1.01): carries out a trade plan you type in

**Status: passed all 9 Strategy Tester scenarios. Not yet tried on a real demo
chart.**

- You set: Buy/Sell, `TriggerPrice`, `LimitPrice`, `StopLoss`, and
  `TP1Price` / `TP2Price` / `TP3Price`.
- Split over the targets: 40% / 35% / 25% (must add up to 100). If the trade
  is too small to split, it uses one position with its take profit at TP2.
- `MoveToBreakevenAfterTP1` = true: after target 1, the stop on the rest moves
  to the entry price.
- `PlanExpiryHours` = 24: cancel if the trigger isn't touched in time
  (0 = never).
- It cancels the plan if the price reaches the stop before the order fills.
  When the plan is over, it removes itself from the chart.
- It needs a hedging account. MagicNumber 20261203.

### Shared by all four bots: the CLOSED message

- When one of a bot's own trades closes, one line goes to the Experts log and
  the phone: buy/sell, lots, entry, close, result in money and % of balance,
  and **why** it closed (take profit, stop loss, break-even stop, exit rule,
  closed by hand, stop out).
- Each close is reported **once**, even with several copies running.
- Closes missed while MT5 was off are reported later (up to 7 days back),
  marked "reported late".

---

## 6. Demo test running now

- **What:** MyBot on **XAUUSDm, EURUSDm and EURGBPm**, default settings,
  one chart per pair, on **H1** (the timeframe that was tested).
- **How long:** about one month, from 21 December 2026.
- **Account:** the $10,000 Exness demo (hedging). **No trades opened by hand
  on it** during the test: they would block the bot on that pair and count
  towards the 3% daily loss limit.
- **Computer:** MT5 runs on a laptop. It must stay on, awake and online for
  the whole month (sleep set to Never, closing the lid set to Do nothing,
  plugged in).
- **What to expect:** in the EURUSD tests MyBot made about one trade a week
  per pair, and the two averages crossed about twice a week (each cross gives
  either a trade or a "skipped" message with the reason). So a month on three
  pairs means roughly 10–15 trades, a small sample.
- **Keep in mind:** the settings were chosen on EURUSD. EURGBP was never
  tested, and on gold the tests lost money in 2026. Christmas and New Year
  weeks are quiet, with wider spreads.
- **Status (21 Dec, from screenshots of MT5):**
  - MyBot started on all three charts at about 20:04 server time on 21 Dec
    (21:04 on the laptop). No MyBot lines before that, so it wasn't running
    earlier in the week: that's why there were no trades.
  - Working: demo account confirmed, Algo Trading on, no warning about phone
    notifications.
  - **Fixed (confirmed 22 Dec):** on 21 Dec the gold chart was on M15 and
    trading hours were still 07:00–20:00. Now all three charts run on **H1**
    with **trading hours off** (the Experts tab says so), as decided on
    14 Dec.
  - 22 Dec: the laptop now runs **MyBot 1.24**, compiled in MetaEditor with
    0 errors, 0 warnings.
  - 22 Dec: MyBot opened its first trade of the test.
  - A separate indicator (PcJ TI v3.11) is on the gold and EURUSD charts.
    Its "no new entries" messages are advice for the trader; MyBot doesn't
    read it, so it can't block MyBot.

## 7. Left to do

Open items, roughly in order. None of these has been started.

0. ~~Compile MyBot 1.24 in MetaEditor (F7).~~ **Done 22 Dec:** compiled on
   the laptop with 0 errors, 0 warnings (this also covers 1.23).
1. **Try PlanTrader on the Exness demo** with a small plan, and check what the
   Strategy Tester couldn't:
   - carrying on after MT5 restarts,
   - removing it from the chart (should cancel any waiting order),
   - "market closed" retries,
   - cancelling a waiting order when another trade opens on the symbol, or
     when the 3% daily loss limit is reached,
   - real spreads, slippage and part-filled orders.
2. **IndexDip: meet the two-period rule.** The Exness 2023–today test has 24
   of the 30 trades needed. More trades on the demo account, or more history,
   are needed before trusting it.
3. **IndexDip: check the live daily candles.** Live, it reads Exness's daily
   candles, which end at the broker's midnight; the long-history test used
   the stock exchange's trading day, so live signals can differ.
4. **Don't run IndexDip on the DAX.** It failed there, and the DAX spread at
   the broker's midnight (about 5.6 points) is 8 × what the test assumed.
5. **Breakout: write its test numbers in the README.** The README says it
   failed but doesn't show the results table.
6. **After the month-long demo test:** compare MyBot's demo results on each
   pair with the test results.
7. **Idea, not decided: a bot built on the teacher's indicator** (PcJ TI
   v3.11). Reviewed on 22 Dec. Its "CANDIDATE" alerts follow exact rules: a
   limit order at the edge of a 1-hour fair value gap (a gap left by a fast
   move), a stop beyond the move, three targets, and filters for S/R zones,
   trend and range. So a bot could follow them and be tested. It only uses
   finished candles (no future data), but nothing shows yet that it makes
   money: the teacher's procedure file has no test results. A bot can't read
   its zones or alerts directly (only its three SMA lines), so its rules
   would have to be copied into a new bot, tested in the Strategy Tester
   first, and kept off the demo account while MyBot's test runs. Waiting for
   the go-ahead. The teacher's files are not stored in this folder.

## Decision log

Newest first. One line per decision.

| Date | Decision |
|---|---|
| 2026-12-22 | MyBot's OPENED message says why it opened the trade (v1.24). Messages only; trading unchanged. |
| 2026-12-21 | One-month demo test of MyBot on XAUUSDm, EURUSDm and EURGBPm; no trades opened by hand on that account. |
| 2026-12-21 | Demo balance set to $10,000 so the 1% rule can work. |
| 2026-12-14 | MyBot trades 24 hours a day: trading hours off by default (v1.23). Tests had found fewer losses with them on. |
| 2026-12-14 | Keep this notes.md file and update it whenever something new is decided. |
| 2026-11-30 | Added PlanTrader (trade plan with 3 targets, 40/35/25, break-even after TP1, 24-hour expiry). |
| 2026-11-30 | All four bots send one CLOSED message per closed trade, with result and reason. |
| 2026-11-28 | IndexDip passed on the three US indices, failed on the DAX. Profit is small. |
| 2026-11-28 | Keep the tools that rebuild the long-history tests; never store the price data. |
| 2026-11-27 | Breakout tested and failed the pass rules; kept as finished. |
| 2026-11-27 | Pass rules fixed: profit, profit factor ≥ 1.2, ≥ 30 trades, biggest drop < 25%. |
| 2026-11-27 | Take profit is optional when a bot closes trades by its own exit rule (added to CLAUDE.md). |
| 2026-11-26 | MyBot may run on several charts at once, one per pair (shared lock per symbol). |
| 2026-11-24 | MyBot defaults chosen on EURUSD H1: trend filter 200, hours 07–20, break-even at 1R. |
| 2026-11-24 | Stopped searching for new MyBot settings: none made money reliably. |
| 2026-11-24 | Safety rules set: demo only, 1% risk, one trade per symbol, 3% daily limit, SL with every order. |
