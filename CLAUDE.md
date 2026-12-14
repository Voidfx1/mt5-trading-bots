# MyBot – rules for every session

This folder holds a beginner's MetaTrader 5 Expert Advisors (MQL5):
MyBot, Breakout and IndexDip, plus the safety code that Breakout and
IndexDip share (TradeSafety.mqh). Follow these rules every time you change
any of the bots.

## Safety rules (never break these)

- **Demo only.** A bot must refuse to open trades on a real-money account
  unless the input `AllowLiveTrading` is set to `true`. Its default is `false`.
- **Risk 1% per trade.** The lot size is worked out so that hitting the stop
  loss loses about 1% of the balance, rounded down. If even the smallest lot
  would risk more, skip the trade.
- **One trade at a time per symbol.** No martingale, no grid, no adding to
  losing trades, no bigger lot size after a loss.
- **Daily loss limit.** Once the whole account has lost 3% in a day, open no
  new trades until the next day.
- **Every trade gets a stop loss the moment it opens.** Send the SL with the
  order itself, never add it afterwards.
  - **Take profit:** also sent with the order, *unless* the strategy closes its
    trades by its own exit rule (for example "close when the day closes below
    the 10-day low"). Then a take profit is optional.
  - After opening, the stop loss may only be moved in the trade's favour
    (break-even / trailing stop): never further away, never removed. A take
    profit that was set is never removed.
- **Notifications.** Every trade opened or closed and every signal skipped
  is written to the Experts log and, if switched on, sent to the phone.

## Code style

- Comment the code in simple, plain English. The owner is learning, so
  explain *why* as well as *what*, and avoid jargon (or explain it).

## Building

- Compile with MetaEditor from the command line and fix until the result is
  **0 errors, 0 warnings**.

## Project notes (notes.md)

- `notes.md` records every decision made about the bots (settings, rules,
  test results, what's left to do). Read it at the start of a session.
- **Whenever something new is decided, update `notes.md` in the same
  session:** change the right section, tick off or add items under
  "Left to do", and add one dated line to the Decision log (newest first).
  Commit it together with the change it describes.
