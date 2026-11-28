# MyBot

MyBot is a beginner's first trading robot ("Expert Advisor") for MetaTrader 5,
written in MQL5 as a learning project.

> **Demo only. Not financial advice.** In our tests MyBot did **not** make money
> reliably (see [Results](#results)). A backtest only shows what would have
> happened in the past; it does not predict the future. Keep it on a demo account.

This folder also holds two later bots, **Breakout** and **IndexDip**, which
share their safety code (`TradeSafety.mqh`). IndexDip's test results are in
[IndexDip](#indexdip) further down.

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
     time. Ignored on Daily and bigger charts.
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
8. **Tells you what it's doing.** Every trade opened, signal skipped, signal
   waiting and stop loss moved to break-even is written in the MT5 **Experts** tab
   and, if switched on, sent as a push notification to the MetaTrader 5 phone app.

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
| UseTradingHours | true | Only open trades between the hours below |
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

**Chosen settings (MyBot's current defaults):** trend filter 200 EMA, trading
hours 07:00–20:00, break-even at 1R, daily loss limit 3%. ADX filter and
trailing stop off.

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

## Files

| File | What it is |
|---|---|
| `MyBot.mq5` | The bot's source code (plain-English comments throughout) |
| `CLAUDE.md` | Rules to follow whenever the bot is changed |
| `backtest_EURUSDm_H1_Exness.ini` | One backtest, EURUSD H1, current defaults |
| `backtest_EURUSDm_D1_Exness.ini` | One backtest, EURUSD Daily, current defaults |
| `optimize_H1_2024-2025.ini`, `optimize_H1_2026.ini` | EURUSD: all 192 combinations, one file per period |
| `gold_test/optimize_XAUUSDm_H1_2024-2025.ini` | Gold: all 96 combinations, 2024–2025 only |
| `gold_test/XAUUSDm_H1_*_before.ini` / `*_after.ini` | Gold: the four before/after runs in the tables |
| `backtest_EURUSD_H1.ini` | The very first test, on MetaQuotes data, before the extra features existed. It has no input list, so it uses whatever settings the tester last had. |
| `Breakout.mq5` | Strategy A: trades 20-day breakouts on daily candles and exits on a 10-day breakout the other way. Tested; it failed the pass rules. |
| `IndexDip.mq5` | Strategy B: buys short dips in rising stock indices (see [IndexDip](#indexdip)) |
| `TradeSafety.mqh` | The safety rules that Breakout and IndexDip share |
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
