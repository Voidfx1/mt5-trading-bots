# MyBot

MyBot is a beginner's first trading robot ("Expert Advisor") for MetaTrader 5,
written in MQL5 as a learning project.

> **Demo only. Not financial advice.** In our tests MyBot did **not** make money
> reliably (see [Results](#results)). A backtest only shows what would have
> happened in the past; it does not predict the future. Keep it on a demo account.

This folder also holds three later bots, **Breakout**, **IndexDip** and
**PlanTrader**, which share their safety code (`TradeSafety.mqh`). IndexDip's
test results are in [IndexDip](#indexdip) further down. PlanTrader carries out
a trade plan you type in yourself; see [PlanTrader](#plantrader).

---

## What it does

1. **Finds a signal.** It works out two moving averages of the price: a fast one
   (last 20 candles) and a slow one (last 50 candles). These are EMAs
   (Exponential Moving Averages), which give more weight to recent candles.
   - Fast line crosses **above** the slow line → **BUY** signal.
   - Fast line crosses **below** the slow line → **SELL** signal.
   - It only looks when a candle has just **closed**, never at the candle that is
     still forming. It uses whatever timeframe the chart is set to (H1, Daily, ...).
2. **Filters out weaker signals** (each filter can be switched off):
   - **Trend filter:** only buy when price is above the 200 EMA (a long-term
     average) and only sell when it is below.
   - **Trend strength filter (ADX):** skip signals when the trend is weak. ADX
     measures how *strong* a trend is, not which way it goes. Off by default.
   - **Trading hours:** only open trades between 07:00 and 20:00 broker server
     time. **Off by default** (since version 1.23), so MyBot opens trades
     24 hours a day whenever the market is open. Ignored on Daily and bigger
     charts.
3. **Runs safety checks** before every trade (see [Safety rules](#safety-rules)).
   If a check fails, it skips the signal and says why.
4. **Opens one trade** with its stop loss and take profit attached:
   - **Stop loss** = 1.5 × ATR(14) away from the entry price. ATR (Average True
     Range) measures how far price has been moving per candle lately.
   - **Take profit** = 2 × the stop loss distance.
   - **Lot size** is worked out so that hitting the stop loss loses about **1% of
     the balance**. It respects the broker's smallest lot, biggest lot and lot step.
5. **Protects the open trade** (optional):
   - **Break-even:** once the trade is in profit by the same distance as the
     stop loss ("1R"), the stop loss moves to the entry price plus a little, so the
     trade can no longer turn into a loss. On by default.
   - **Trailing stop:** the stop loss follows price at a distance (in ATRs),
     locking in more profit as price moves. Off by default.
6. **Daily loss limit:** after losing 3% of the balance in one day (all trades on
   the account count, including ones you open by hand), it opens no new trades
   until the next day.
7. **Market closed?** If a signal comes while the broker says the market is
   closed (for example just after the weekend), it says it is WAITING and tries
   again every 60 seconds until that candle ends.
8. **Tells you what it's doing.** Every trade opened, trade closed, signal
   skipped, signal waiting and stop loss moved to break-even is written in the
   MT5 **Experts** tab and, if switched on, sent as a push notification to the
   MetaTrader 5 phone app. Each trade opened says **why** it was opened; see
   [When a trade opens](#when-a-trade-opens) and
   [When a trade closes](#when-a-trade-closes).

### Settings (inputs)

You can change these without touching the code: right-click the chart →
Expert list → Properties → Inputs.

| Input | Default | What it does |
|---|---|---|
| AllowLiveTrading | false | Allow trading on a real-money account. **Keep false.** |
| FastEMAPeriod / SlowEMAPeriod | 20 / 50 | The two moving averages |
| ATRPeriod | 14 | Candles used to measure volatility |
| ATRMultiplier | 1.5 | Stop loss distance = ATR × this |
| RewardRatio | 2.0 | Take profit distance = stop loss distance × this |
| RiskPercent | 1.0 | % of balance lost if the stop loss is hit |
| DailyLossLimitPercent | 3.0 | No new trades for the rest of the day after losing this % (0 = off) |
| TrendEMAPeriod | 200 | Trend filter EMA (0 = off) |
| ADXMinimum / ADXPeriod | 0 / 14 | Skip signals when ADX is below this (0 = off) |
| UseTradingHours | false | Only open trades between the hours below (false = trade 24 hours a day) |
| TradingStartHour / TradingEndHour | 7 / 20 | Trading window, broker server time |
| BreakevenAtR | 1.0 | Move stop loss to break-even at this much profit, in R (0 = off) |
| BreakevenLockR | 0.1 | Place it this many R past the entry, to cover costs |
| TrailingATRMultiplier | 0 | Trailing stop distance in ATRs (0 = off) |
| TrailingStartR | 1.0 | Trailing starts at this much profit, in R |
| EnablePushNotifications | true | Send messages to your phone |
| RetrySeconds | 60 | How often to retry when the market is closed |
| MagicNumber | 20261123 | ID number stamped on MyBot's trades |

**"R"** means the distance from the entry price to the *original* stop loss,
i.e. the amount you risked. "1R of profit" = price has moved in your favour by
the same distance as your stop loss.

---

## Safety rules

These are built into the code and must never be broken (see also
[CLAUDE.md](CLAUDE.md)):

- **Demo only.** MyBot refuses to trade a real-money account unless
  `AllowLiveTrading` is set to `true` (default `false`). It checks when it starts
  **and** before every trade. If MT5 isn't connected yet, it waits instead of
  guessing. If the account turns out to be real money, it removes itself.
- **One trade at a time per symbol.** Any open trade on that symbol counts,
  including ones you opened by hand.
- **No martingale, no grid, no adding to losing trades, no bigger lot after a
  loss.** The lot size only depends on the balance and the stop distance, so after
  a loss the next lot is the same size or smaller.
- **Every trade is sent with its stop loss and take profit.** Afterwards the stop
  loss can only move in the trade's favour (break-even / trailing stop): never
  further away, never removed. The take profit is never removed.
- **Never risks more than planned.** The lot size is rounded *down*. If even the
  smallest lot would risk more than 1%, the trade is skipped.
- **Daily loss limit** of 3% (see above).

---

## How to use it

1. This folder belongs in MT5's `MQL5\Experts` folder.
2. Open `MyBot.mq5` in MetaEditor and press **F7** (Compile). It should finish
   with **0 errors, 0 warnings**.
3. In MT5, drag **MyBot** from the Navigator onto a chart. Tick
   **Allow Algo Trading** and click OK. Make sure the **Algo Trading** button in
   the toolbar is on (green).
4. The **Experts** tab should show a `MyBot: started ...` line, followed by a
   `MyBot: trend filter ...` line listing which features are switched on.
5. For phone notifications: in the MT5 phone app go to Settings and copy your
   **MetaQuotes ID**, then in MT5 on the PC go to Tools → Options →
   Notifications, tick **Enable Push Notifications** and paste the ID.

MyBot only runs while MT5 is open and the computer is on and awake.

### Running MyBot on several charts

You can attach MyBot to several charts at once, one per pair (for example
EURUSDm, USDJPYm, AUDUSDm and USDCADm, all H1). Each chart runs its own copy:

- Each copy only opens and looks after trades on **its own chart's pair**.
- The **daily loss limit adds up the whole account**, so once the account as a
  whole is down 3% for the day, every copy stops opening new trades. Trades
  that are already open keep their stop loss, so on a bad day the total loss
  can still go past 3% (each open trade risks about 1% more).
- All copies can share the same MagicNumber; their trades are told apart by pair.
- If MyBot is put on two charts of the **same** pair by mistake, a shared lock
  (visible in MT5 under Tools → Global Variables, F3) stops both copies opening
  a trade there at the same moment. It's still best to have one copy per pair.
- If several copies send phone notifications at the same moment, MyBot waits
  and retries, because MT5 only accepts about 2 notifications per second.

### When a trade opens

Since version 1.24, MyBot's `OPENED` message ends with the **main reason** it
opened the trade, so you see it on your phone too. For example (made-up
numbers):

```
MyBot: OPENED BUY 0.54 lots on EURUSDm at 1.06982 | SL 1.06800 | TP 1.07346 | risk 98.28 USD (0.98% of balance) | why: 20 EMA crossed above 50 EMA on H1, price above 200 EMA (uptrend)
```

- The reason only names the filters that are switched on. With the ADX
  filter on it adds, for example, `ADX 27.3 (strong trend)`.
- Two more lines go to the **Experts** tab only (too long for the phone): the
  same reason with the actual numbers, and how the stop loss, take profit and
  lot size were worked out:

```
MyBot: WHY BUY on EURUSDm - on the H1 candle that closed at 2026.12.22 14:00 server time, the 20 EMA (1.06951) moved above the 50 EMA (1.06942). One candle earlier it was at or below it (1.06935 vs 1.06940). The candle closed at 1.06975, above the 200 EMA (1.06850), so the long-term trend is up.
MyBot: WHY these prices - the stop loss is 0.00182 away from the entry (1.50 x ATR(14) of 0.00121, how far price has been moving per candle lately). The take profit is 2.00 x that distance. The lot size makes hitting the stop loss lose about 0.98% of the balance.
```

This only changes the messages. MyBot decides and places its trades exactly
as before.

### When a trade closes

All four bots (MyBot, Breakout, IndexDip and PlanTrader) send **one message**
whenever one of their own trades closes, to the Experts tab and your phone:

```
MyBot: CLOSED SELL 0.05 lots on EURUSDm | entry 1.09397 | close 1.09033 | +18.20 USD (+0.60% of balance) | why: take profit
```

- **Result** is the trade's real result, costs included (swap, commission,
  fees). The **%** compares it with the balance just before the trade closed.
- **why** is one of:
  - `take profit`: price reached the take profit.
  - `stop loss`: price reached the stop loss the trade opened with.
  - `break-even stop (stop loss moved from X to Y)`: price reached a stop
    loss that had been moved to the entry price or better.
  - `exit rule (...)`: the bot closed it by its own exit rule (Breakout,
    IndexDip), followed by the reason, for example
    `exit rule (day closed at 0.65412, below the 10-day low of 0.65450)`.
  - `closed by hand in MT5` / `in the phone app` / `on the MT5 website`.
  - Rarer: `stop out` (the broker closed it because the account ran short of
    margin), `closed by a bot or script`.
- Each trade is reported **once**, even with several copies of a bot running:
  for each pair, a shared note (`MyBot.closed.<MagicNumber>.<pair>`, under
  Tools → Global Variables, F3) remembers the last close reported.
- If MT5 was closed or offline when a trade closed, the message comes when the
  bot next runs (for closes in the last 7 days), with
  `closed <date and time> server time (reported late)` at the end.
- Trades you opened by hand, and other bots' trades, get no message.

The code for this is in `TradeSafety.mqh` (part 2). MyBot keeps its own copy of
the other safety code, so it includes only that part.

---

## How we tested it

- **Tool:** the MT5 Strategy Tester, using price history from an Exness demo
  account, modelling "1 minute OHLC", leverage 1:100, risk 1% per trade.
  (Exness Standard accounts add an "m" to symbol names, e.g. `EURUSDm`.)
- **Markets:** EURUSD on H1 with a **$1,000** start, and gold (XAUUSD) on H1 with
  a **$10,000** start. Gold needs the bigger deposit: at $1,000 even the smallest
  gold lot (0.01) usually risks more than 1%, so most trades would be skipped.
- **Two separate periods:**
  - **2024–2025** is used to **choose** the settings.
  - **2026** (1 January – 23 November) is kept back to **check** them.

  Why: if you try many settings and keep the one that looked best on old data,
  it often only "fits" that data and fails on new data. Checking on a period that
  was never used for choosing gives a more honest answer.
- **What was tried:** the core strategy (20/50 EMA, stop loss 1.5 × ATR, take
  profit 2×, 1% risk) was never changed. Only the extra features were switched
  on and off: trend filter (off/200), ADX filter (off/5/10/15/20/25), trading
  hours (off/on), break-even (off/1R), trailing stop (off/2 × ATR) and, for
  EURUSD, the daily loss limit (off/3%).
- **"Before"** = all extra features off. **"After"** = the chosen settings.

**How to read the tables**

- **Profit factor** = money won ÷ money lost. Above 1.00 made money, below 1.00
  lost money, about 1.00 is break-even.
- **Win rate** = share of trades that made money. With wins about twice the
  size of losses, MyBot needs to win roughly a third of its trades to break even.
- **Biggest drop** = the largest fall from a high point (also called "maximum
  drawdown"). *Balance* counts closed trades only; *equity* also counts trades
  that were still open.

---

## Results

**Summary: no setting we tried made money reliably.** The extra features made
the losses smaller, but none of them gave MyBot a real advantage. Testing of new
settings was then stopped on purpose, because searching ever more settings mainly
increases the chance of finding one that only looks good by luck.

### EURUSD H1 ($1,000 start)

**Chosen settings (MyBot's defaults up to version 1.22):** trend filter
200 EMA, trading hours 07:00–20:00, break-even at 1R, daily loss limit 3%.
ADX filter and trailing stop off.

> **Changed in version 1.23:** trading hours are now **off** by default, so
> MyBot trades 24 hours a day. This was the owner's choice, not a test result:
> the tests found fewer losses *with* trading hours on, in both periods. (These
> settings with trading hours off were one of the 192 combinations tried, but
> their numbers weren't kept.) The tables below are for the settings above,
> with trading hours **on**.

> **Honesty note:** for EURUSD this was **not** a fully clean test. We tried all
> 192 combinations on both periods and kept the features that reduced losses in
> *both* (trend filter and trading hours). Break-even was kept because it was
> asked for; its effect was mixed. So 2026 helped choose these settings. None of
> the 192 combinations made money in both periods.

**2024–2025**

| | Before | After |
|---|---|---|
| Profit / loss | −$109.26 | +$28.41 |
| Trades | 226 | 101 |
| Profit factor | 0.92 | 1.06 |
| Biggest drop (equity) | 16.3% | 13.4% |

**2026**

| | Before | After |
|---|---|---|
| Profit / loss | −$224.55 | −$19.36 |
| Trades | 91 | 42 |
| Profit factor | 0.62 | 0.91 |
| Biggest drop (equity) | 28.9% | 10.5% |

The per-period numbers come from the tester's combination runs, which don't
record the win rate or the balance drop. Here is one continuous run over the
whole period with every figure:

**Whole period, January 2024 – November 2026**

| | Before | After |
|---|---|---|
| Profit / loss | −$309.37 | +$15.87 |
| Trades | 317 | 143 |
| Win rate | 30.0% | 46.2% |
| Biggest drop (balance) | $350.83 (34.2%) | $143.53 (12.6%) |
| Profit factor | 0.83 | 1.02 |

**What it means:** the filters cut the losses a lot and made the drops much
smaller, but 2026 still lost money, and a profit factor of 1.02 over the whole
period is break-even. The higher win rate is partly an illusion: break-even
turns many trades into tiny wins of about +$1.

### Gold (XAUUSD) H1 ($10,000 start)

This was a **clean test.** The settings were chosen from **2024–2025 only**,
using a rule fixed before looking at any results: highest profit factor among
combinations with at least 60 trades; if tied, the one with the fewest features
switched on. Then those exact settings were run **once** on 2026, and nothing
was changed afterwards. (The daily loss limit stayed on at 3% and was not tuned.)

**Chosen settings:** trend filter 200 EMA, ADX filter at 15, trading hours
07:00–20:00, daily loss limit 3%. Break-even and trailing stop off.

**2024–2025** (used to choose the settings)

| | Before | After |
|---|---|---|
| Profit / loss | +$6.00 | +$2,032.33 |
| Trades | 185 | 81 |
| Win rate | 34.6% | 43.2% |
| Biggest drop (balance) | $1,913.94 (16.4%) | $1,142.02 (9.4%) |
| Biggest drop (equity) | 17.1% | 9.8% |
| Profit factor | 1.00 | 1.41 |

**2026** (kept back, run once)

| | Before | After |
|---|---|---|
| Profit / loss | −$533.29 | −$671.87 |
| Trades | 93 | 35 |
| Win rate | 31.2% | 25.7% |
| Biggest drop (balance) | $1,206.19 (11.8%) | $901.23 (9.0%) |
| Biggest drop (equity) | 12.6% | 10.1% |
| Profit factor | 0.90 | 0.68 |

**What it means:** the great 2024–2025 result was mostly a fit to the past. On
2026, which the settings had never seen, they lost *more* than the bot with no
extra features, and won only about a quarter of their trades. The only
improvement was a smaller biggest drop, mainly because it traded far less. A
likely reason: gold rose strongly through most of 2024–2025, so a rule that
mostly buys above a long-term average fitted that stretch well. 35 trades is a
small sample, but it gives no reason to think these settings work.

---

## IndexDip

IndexDip is a separate bot (`IndexDip.mq5`) for stock market indices such as
the S&P 500. It looks at **daily** candles and only ever **buys**.

**The idea:** in a market that is going up over the long run, sharp drops of a
day or two often bounce back within a few days. IndexDip tries to buy those
short dips and sell soon after the bounce.

- **Buy** when yesterday's close is **above the 200-day average** (the market is
  in a long-term uptrend) **and** RSI(2) is **below 10** (the last two days fell
  sharply). RSI is a 0–100 score of how much price rose compared with how much it
  fell lately; RSI(2) only looks at the last two days, and below 10 means "sharp
  drop". The averages here are simple averages (SMA) of the last N daily closes.
- **Sell** (the exit rule) when a day closes **above the 5-day average**.
- **Stop loss** = 3 × ATR(14) below the entry, sent with the order. There is
  **no take profit**, because the exit rule closes the trade.
- It follows the same safety rules as MyBot (demo only, 1% risk, one trade per
  symbol, 3% daily loss limit, notifications). The one difference is the
  missing take profit, which [CLAUDE.md](CLAUDE.md) allows when a bot closes its
  trades by its own exit rule.

The settings (200 / RSI 2 below 10 / 5 / ATR 14 × 3) were fixed **before** any
test and never changed or tuned.

### Pass rules

Fixed before testing. A test passes only if it:

1. makes a profit,
2. has a profit factor of **1.2 or higher**,
3. has **at least 30 trades** (fewer is too small a sample to trust), and
4. has a biggest drop **under 25%**.

### First test: Exness price history

Exness only has S&P 500 (`US500m`) prices from mid-2023, with big gaps until
mid-2024, so there was nothing to test before 2023. From 1 January 2023 to
26 November 2026 IndexDip made **+$462.57** (profit factor 4.45, win rate
87.5%, biggest drop 1.42%), but from only **24 trades**. That is short of the
30 needed, so this period **did not pass**, and more history was needed.

### Second test: 23 years of index history

**How it was done**

- Daily prices from **Yahoo Finance** were loaded into a *separate* copy of MT5
  as "custom symbols" (home-made symbols with your own prices). The live MT5
  and its charts were never used for this.
- Each custom symbol got the trading conditions of the matching Exness symbol:
  contract size, smallest lot, lot step, spread and overnight swap.
- Test period: from the start of the data (January 2000; MT5 uses the first few
  months to warm up) to **31 December 2022**. $10,000 start, leverage 1:100,
  "1 minute OHLC".
- Each day is one price bar (open, high, low, close). Because IndexDip has no
  take profit, it doesn't matter whether the day's high or low came first.
  The tester report shows "history quality 0%"; that is only MT5's label for
  data with one bar per day, not a sign of wrong prices.
- **The data was checked** against well-known closing prices: S&P 500 13 of 13,
  Nasdaq 100 6 of 6, Dow Jones 8 of 8, DAX 7 of 7 matched.
- **One weakness:** Yahoo's S&P 500 file has no real opening prices before
  mid-2006 (each "open" is just the day before's close), so overnight jumps
  are hidden in those years. A separate S&P run on **2007–2022 only** also
  passed: +$884.28, profit factor 1.42, 123 trades, biggest drop 4.52%. The
  other three indices have real opening prices almost every day.

**Costs assumed**

| Index | Exness symbol | Money per point, 1 lot | Smallest lot | Spread used | Swap on buys |
|---|---|---|---|---|---|
| S&P 500 | US500m | $1 | 0.14 | 0.50 points | −7.40% a year |
| Nasdaq 100 | USTECm | $1 | 0.05 | 1.12 points | −7.57% a year |
| Dow Jones | US30m | $1 | 0.05 | 1.0 point | −7.13% a year |
| DAX | DE30m | €1 (taken as $1.0956) | 0.07 | 0.7 points | −7.72% a year |

- **Spread** (the gap between the buy and sell price, paid on every trade):
  for the Nasdaq, Dow and DAX this is the median of one week of real Exness
  prices (16–20 November 2026). For the S&P, Exness publishes no typical figure,
  so 0.50 was taken from spread-tracking websites; it was later measured at
  0.40, so 0.50 is slightly cautious. With the S&P spread **doubled to 1.00**,
  IndexDip still passed: +$1,310.91, profit factor 1.52, 160 trades, biggest
  drop 4.59%.
- **Swap** (the overnight fee for holding a trade): Exness's current fee per
  lot per night, turned into a yearly percentage of the price and charged every
  night (three times on Fridays, as Exness does). Real fees were lower in the
  years when interest rates were near zero, so this is probably harsher than
  reality for those years.
- **No commission** was added, as on an Exness Standard account, where the
  cost is in the spread.
- **DAX:** Exness pays DAX profits in euros, but the test account is in dollars,
  and MT5 had no euro-to-dollar history for 2000–2022. So one fixed rate was
  used (1.0956, the rate on 27 November 2026). Because every trade is sized to
  risk 1% of the balance, the result in percent barely depends on that rate.

**Results, January 2000 – 31 December 2022**

| Index | Profit / loss | Profit factor | Trades | Win rate | Biggest drop | Result |
|---|---|---|---|---|---|---|
| S&P 500 | +$1,503.98 | 1.59 | 160 | 68.8% | 4.52% | **PASS** |
| Nasdaq 100 | +$981.52 | 1.31 | 173 | 63.0% | 3.81% | **PASS** |
| Dow Jones | +$1,742.28 | 1.59 | 179 | 72.1% | 4.17% | **PASS** |
| DAX | −$339.23 | 0.89 | 154 | 61.7% | 8.68% | **FAIL** |

*Biggest drop* here is the larger of the balance drop and the equity drop.

**The crash years on their own** (each year tested separately, starting again
from $10,000)

| Index | 2008 | 2020 | 2022 |
|---|---|---|---|
| S&P 500 | $0.00 (0 trades) | −$10.78 (8 trades) | −$82.87 (2 trades) |
| Nasdaq 100 | −$100.87 (1 trade) | +$72.91 (7 trades) | −$66.69 (2 trades) |
| Dow Jones | $0.00 (0 trades) | −$123.11 (5 trades) | −$12.46 (4 trades) |
| DAX | −$101.30 (1 trade) | −$347.16 (9 trades) | +$28.04 (3 trades) |

- **2008:** the 200-day trend rule kept IndexDip almost completely out of the
  market, because prices stayed below their 200-day average nearly all year.
  At most one trade per index, losing about 1%.
- **2020:** on the three US indices it bought in late February, just as the
  Covid crash began, and was stopped out. After that it stayed out while prices
  were below their 200-day average. The DAX did worst: 6 of its 9 trades lost.
- **2022:** it traded in January. Once prices fell below their 200-day average
  it mostly stopped buying.
- The biggest drop in any of these years was **4.18%** (DAX, 2020). All the
  others were 2.52% or less.

**The single worst losing trade on each index**

| Index | Bought | Stopped out | Loss (including swap) |
|---|---|---|---|
| S&P 500 | 20 Jun 2018 | 25 Jun 2018 | −$120.21 |
| Nasdaq 100 | 9 Dec 2014 | 16 Dec 2014 | −$113.10 |
| Dow Jones | 18 Jun 2018 | 25 Jun 2018 | −$120.17 |
| DAX | 6 Nov 2007 | 19 Nov 2007 | −$108.67 |

Each one hit its stop loss at the stop price: about 1% of the balance, plus
a few dollars of swap.

**The bot behaved as designed** in every run: every trade had a stop loss and no
take profit, the risk was 0.84–1% per trade (lot sizes are rounded *down*, so
sometimes a little under 1%), every trade ended by the exit rule or at the stop
loss, and there were no errors.

### Conclusion

- **IndexDip passed on the three US indices and failed on the DAX.**
- **Three US passes are weaker evidence than they sound.** The S&P 500, Nasdaq
  100 and Dow Jones rise and fall together most of the time, so they are close
  to one test, not three. The DAX was the only truly different market, and
  there it lost money: in 13 of the 21 years it traded. Costs aren't the reason:
  even with no swap at all it would have made only about $65 in 22 years.
- **The profit is small.** Over about 22½ years on $10,000 the S&P made about
  **0.6% a year**, the Nasdaq **0.4%** and the Dow **0.7%**. IndexDip is only in
  a trade a small part of the time (about 8% of all days on the S&P) and risks
  1% per trade, so the gains stay small.
  Overnight swaps eat a large share: on the S&P they cost $549, about a quarter
  of what the trades made before swaps.
- **The original two-period rule is still not met.** The Exness 2023–today
  test had only 24 trades, short of the 30 needed.
- **Things a backtest can't show:**
  - The live bot reads Exness's own daily candles, which end at the broker's
    midnight. The test used the stock exchange's trading day, so live signals
    can differ.
  - At the broker's midnight, when IndexDip would act live, the DAX spread is
    about 5.6 points, eight times the 0.7 used here.

---

## PlanTrader

PlanTrader has no strategy of its own. **You** decide the trade (buy or sell,
entry, stop loss, three targets) and type it into the bot's inputs. The bot
then carries out that one plan and looks after the trade. It follows every
safety rule in `CLAUDE.md`: demo only, 1% risk, one trade per symbol, the 3%
daily loss limit, and a stop loss sent with every order.

What it does, step by step:

1. **Waits** until the price touches `TriggerPrice`. For a buy it watches the
   **Bid** (the price you can sell at, the one the chart normally shows). For
   a sell it watches the **Ask** (the price you can buy at, a little higher).
2. **Places a limit order** at `LimitPrice`, with the stop loss and take
   profit attached. A limit order waits until the price comes to `LimitPrice`
   or better. If the price is *already* there, it buys or sells straight away.
3. **Sizes the trade** so that hitting the stop loses `RiskPercent` of the
   balance (1%), rounded down.
4. **Splits it into three positions**, one per target (40% / 35% / 25% by
   default), each with its own take profit. If the trade is too small to split
   (every part must be at least the broker's smallest lot, 0.01), it uses **one**
   position with its take profit at TP2.
5. **Moves the stop to the entry price** (break-even) on the positions still
   open once target 1 is reached.
6. **Cancels the plan** if the trigger isn't touched within `PlanExpiryHours`,
   or if the price reaches the stop loss before the order fills.
7. **Checks the prices first**, and refuses to start if they make no sense.
8. **Reports every step** to the Experts log and your phone: waiting,
   triggered, order placed, filled, stop moved, cancelled, finished. Each
   position that closes (a target hit, the stop loss, the break-even stop, or
   closed by hand) gets its own `CLOSED` message with its result and why (see
   [When a trade closes](#when-a-trade-closes)).

When the plan is over (finished or cancelled), PlanTrader **takes itself off
the chart**, so the same plan can never run twice by accident.

### How to fill in the inputs

Open the chart of the symbol you want to trade (for example `XAUUSDm`), drag
PlanTrader onto it, and fill in the **"Your trade plan"** group. Type prices
exactly as the chart shows them (for example `2638.50` for gold, `1.08450` for
EURUSD).

| Input | What to type |
|---|---|
| `Direction` | Buy or Sell |
| `TriggerPrice` | The price that starts the plan. Nothing happens until the price touches it. |
| `LimitPrice` | Your entry price: where the limit order waits. |
| `StopLoss` | Your stop loss price. Buy: below the entry. Sell: above it. |
| `TP1Price`, `TP2Price`, `TP3Price` | Your three targets, nearest first. Buy: above the entry and going up. Sell: below it and going down. All three are needed. |
| `TP1Percent`, `TP2Percent`, `TP3Percent` | How much of the trade closes at each target (40 / 35 / 25). They must add up to 100. A 0 means no position for that target. |
| `MoveToBreakevenAfterTP1` | `true` = once target 1 is reached, the stop on the rest moves to the entry price. |
| `PlanExpiryHours` | Cancel the plan if the trigger isn't touched within this many hours (24). 0 = no time limit. |
| `RiskPercent` (in the "Safety" group) | % of your balance lost if the stop is hit (1.0). |
| `MagicNumber` (in the "Other" group) | The bot's ID number. Only change it if you run two PlanTraders at once. |

**Example (made-up numbers, not advice).** Gold is at 2,650 and you want to buy
if it dips to 2,640:

| Input | Value |
|---|---|
| `Direction` | Buy |
| `TriggerPrice` | 2640.00 |
| `LimitPrice` | 2638.00 |
| `StopLoss` | 2630.00 |
| `TP1Price` / `TP2Price` / `TP3Price` | 2650.00 / 2660.00 / 2675.00 |

On a $10,000 demo account, 1% is $100. The stop is 8.00 below the entry, and
one lot of gold is 100 ounces, so one lot would lose $800. The bot therefore
trades 0.12 lots, split 0.05 / 0.04 / 0.03 over the three targets. For a
**sell**, everything flips: the stop goes above the entry and the targets
below it, and the trigger watches the Ask.

Good to know:

- **"Touch" works from either side.** If the price is already past the
  trigger when you start, the plan waits for it to come back to the trigger.
- **A limit on the other side of the trigger fills at once.** For example, a
  buy with trigger 2640 and limit 2642: when the Bid touches 2640 the Ask is
  normally already below 2642, so the bot buys straight away. The size is still worked
  out from `LimitPrice`, so a better fill only means a smaller risk (unless the
  broker fills worse than the price it showed, called "slippage").
- **The time limit only counts until the trigger.** After that, the order waits
  until it fills or the price reaches the stop.
- **One trade per symbol.** When the plan triggers, it is skipped (and
  cancelled) if any trade or waiting order is already on that symbol: another
  bot's, or one you placed by hand. While its order waits, it is cancelled if
  another trade opens on the symbol or the 3% daily loss limit is reached.
- **After a restart it carries on.** The plan's progress is saved in MT5's global variables
  (press F3 to see the ones starting with `PlanTrader.`). After MT5 restarts, or
  you change the chart's timeframe, the bot carries on where it was instead of
  starting again. Don't switch the chart to a **different symbol** while a plan
  runs.
- **Removing the bot** from the chart cancels the plan and deletes any order
  still waiting. Open positions keep their stop loss and take profit, but the
  stop is no longer moved to break-even. To carry on looking after them,
  attach PlanTrader again with the same numbers.
- It needs a **hedging** account (one that can hold several positions on one
  symbol). Exness demo accounts are hedging accounts. On a "netting" account
  it refuses to start.

### How it was tested

The tests use **PLANTEST**, a made-up market built by
`strategy_tests/plan_tests/MakePlanTestSymbol.mq5`. It copies gold's trading
conditions from Exness (100 ounces per lot, lots in steps of 0.01), but its
prices are drawn by hand, tick by tick, so that each test walks the bot through
particular steps. The prices are not gold's real prices. Each test is one
`.ini` file in `strategy_tests/plan_tests`: $10,000 deposit, every tick, run in
a **separate** copy of MT5 (never the live one).

| # | Made-up plan | What happened | Result |
|---|---|---|---|
| 1 | Buy: trigger 1995, limit 1994, stop 1989, targets 2000 / 2005 / 2010 | Waited, triggered, three limit orders (0.08 / 0.07 / 0.05 lots) filled at 1993.997. Target 1 hit, stop moved to the entry, then targets 2 and 3 hit. | +$205.05 |
| 2 | Sell: trigger 2005 (Ask), limit 2006, stop 2011, targets 2000 / 1995 / 1990 | Filled at 2006.004, target 1 hit (+$48.09), stop moved to the entry. The price came back and the break-even stop closed the rest. | +$48.07 |
| 3 | Buy with the limit (1996) above the trigger (1995) | Bought 0.20 lots straight away at 1995.20, better than the limit. Then the price fell to the stop. | −$84.02 (0.84%) |
| 4 | Buy with a very wide stop (50 below the entry) | Only 0.02 lots: too small to split, so one position. At target 1 the stop moved to the entry, and the position closed at TP2. | +$22.00 |
| 5 | Buy: limit 1994, stop 1992 | For one moment the spread jumped to 2.70: the Bid fell below the stop while the Ask stayed above the limit, so nothing filled. The order was deleted and the plan cancelled. | $0 |
| 6 | Buy with a trigger (1990) the price never touches | Waited from 9 Nov 00:00 and cancelled at 10 Nov 00:00, exactly 24 hours later. | $0 |
| 7 | Buy with the stop **above** the entry | Refused to start: "the stop loss must be BELOW the entry". | $0 |
| 8 | Sell with the targets **above** the entry | Refused to start: "the targets must be BELOW the entry". | $0 |
| 9 | Percentages 40 / 35 / 30 (= 105) | Refused to start: "must add up to 100 (they add up to 105)". | $0 |

All nine did exactly what the plan said. The tester log shows every order sent
with its stop loss and take profit in the same request (for example `buy limit
0.08 PLANTEST at 1994.000 sl: 1989.000 tp: 2000.000`). Risk sizing was right
every time: $100 (1.00%) at the stop, or less when the fill was better
(test 3). In test 2 the break-even stop filled 0.002 away from the entry, so
those two positions lost $0.01 each. That is the "slippage" a break-even stop
can still have.

**Not covered by these tests** (they can't be made to happen in the Strategy
Tester, or need a real account):
- carrying on after an MT5 restart;
- removing the bot from the chart;
- "market closed" retries;
- cancelling a waiting order because of the daily loss limit or another trade
  on the symbol;
- refusing a netting account;
- the broker's real spreads, slippage and part-filled orders.

Try a small plan on the demo account before relying on it.

**To re-run the tests:**
1. Make a separate MT5 copy and log in to a demo account there (step 1 of the
   index rebuild below). The tester needs an account, and the script copies
   `XAUUSDm`'s trading conditions.
2. Copy `MakePlanTestSymbol.mq5` into `<copy>\MQL5\Scripts`, compile it in that
   copy's MetaEditor, and run it on an `XAUUSDm` chart. It only creates PLANTEST;
   it never trades.
3. Copy `PlanTrader.ex5` into `<copy>\MQL5\Experts\MyBot`.
4. Run each `.ini` with the command at its top.

Note that the tester's end date means midnight at the *start* of that day, so
each test ends on the day after its plan.

---

## Files

| File | What it is |
|---|---|
| `MyBot.mq5` | The bot's source code (plain-English comments throughout) |
| `CLAUDE.md` | Rules to follow whenever the bot is changed |
| `notes.md` | Short summary of every decision so far, and what's left to do |
| `backtest_EURUSDm_H1_Exness.ini` | One backtest, EURUSD H1, the settings in the results tables (trading hours on) |
| `backtest_EURUSDm_D1_Exness.ini` | One backtest, EURUSD Daily, current defaults |
| `optimize_H1_2024-2025.ini`, `optimize_H1_2026.ini` | EURUSD: all 192 combinations, one file per period |
| `gold_test/optimize_XAUUSDm_H1_2024-2025.ini` | Gold: all 96 combinations, 2024–2025 only |
| `gold_test/XAUUSDm_H1_*_before.ini` / `*_after.ini` | Gold: the four before/after runs in the tables |
| `backtest_EURUSD_H1.ini` | The very first test, on MetaQuotes data, before the extra features existed. It has no input list, so it uses whatever settings the tester last had. |
| `Breakout.mq5` | Strategy A: trades 20-day breakouts on daily candles and exits on a 10-day breakout the other way. Tested; it failed the pass rules. |
| `IndexDip.mq5` | Strategy B: buys short dips in rising stock indices (see [IndexDip](#indexdip)) |
| `PlanTrader.mq5` | Carries out one trade plan you type into its inputs (see [PlanTrader](#plantrader)) |
| `TradeSafety.mqh` | Part 1: the safety rules that Breakout, IndexDip and PlanTrader share. Part 2: the `CLOSED` message that all four bots (MyBot too) send when a trade closes |
| `strategy_tests/plan_tests/*.ini` | The nine PlanTrader tests in the table above |
| `strategy_tests/plan_tests/MakePlanTestSymbol.mq5` | MT5 script that builds PLANTEST, the made-up market the PlanTrader tests run on (it never trades) |
| `strategy_tests/*.ini` | Breakout and IndexDip on Exness price history: before 2023, and 2023 to today |
| `strategy_tests/spx_history/*.ini` | IndexDip on S&P 500 history from 2000 (main run, 2008/2020/2022, 2007–2022 check, double-spread test) |
| `strategy_tests/index_history/*.ini` | IndexDip on Nasdaq 100, Dow Jones and DAX history from 2000 |
| `history_tools/Get-IndexData.ps1` | Downloads the daily index prices from Yahoo Finance again and writes the price files the import scripts read |
| `history_tools/ImportSPX.mq5`, `ImportSPX_S100.mq5` | MT5 scripts that build the S&P 500 custom symbol (normal spread / doubled spread) |
| `history_tools/ImportIndices.mq5` | MT5 script that builds the Nasdaq 100, Dow Jones and DAX custom symbols |
| `history_tools/ReadExnessSpecs.mq5` | MT5 script that reads Exness's trading conditions and measures spreads (it only reads, it never trades) |

**Not stored in git** (see `.gitignore`): the compiled bot (`MyBot.ex5`) and
the tester reports (`.htm`, `.png`, `.xml`, `.csv`), and the downloaded index
prices. They are large and can be recreated: compile `MyBot.mq5`, then run a
test; for the prices, run `history_tools\Get-IndexData.ps1`.

**To re-run a test:** close MT5, then run

```
"C:\Program Files\MetaTrader 5\terminal64.exe" /config:"<full path to the .ini file>"
```

MT5 runs the test, saves the report next to the `.ini` file, and closes.

The long-history IndexDip tests (`spx_history`, `index_history`) are different:
they ran in a **separate** copy of MT5 that held the custom index symbols,
using the command written at the top of each `.ini` file. That copy has since
been deleted; the tools to rebuild it are in `history_tools/`. **The price data
is not stored in this folder: the scripts download it again from Yahoo
Finance.**

To rebuild it:

1. Copy `C:\Program Files\MetaTrader 5` to a new folder, start that copy's
   `terminal64.exe` with `/portable`, and log in to a demo account there (the
   Strategy Tester needs an account).
2. Run `history_tools\Get-IndexData.ps1 -OutFolder "<new folder>\MQL5\Files"`.
   It downloads the four indices again and writes the price files.
3. Copy the `.mq5` files from `history_tools` into `<new folder>\MQL5\Scripts`,
   compile them in that copy's MetaEditor, and run `ImportSPX`,
   `ImportSPX_S100` and `ImportIndices` on a chart. Use a chart symbol your
   broker really has: on Exness there is no `EURUSD` (it is `EURUSDm`), and a
   script started on a chart that can't open never runs.
4. If the new folder isn't `C:\Users\USER\MT5_Portable_Test`, change the path
   in the command at the top of each `.ini` file, then run them.

Yahoo can correct old prices or change its download, so a fresh download may
not match the tested data exactly. (Converting the files that were downloaded
for these tests with `Get-IndexData.ps1 -UseExisting` gave back exactly the
prices that were tested.)

No account numbers, passwords or personal details are stored in this folder.
MT5 keeps your login details in its own files, outside this folder.
