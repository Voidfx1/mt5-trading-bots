# MyBot – rules for every session

This folder holds a beginner's first MetaTrader 5 Expert Advisor (MQL5).
Follow these rules every time you change the bot.

## Safety rules (never break these)

- **Demo only.** The bot must refuse to open trades on a real-money account
  unless the input `AllowLiveTrading` is set to `true`. Its default is `false`.
- **One trade at a time per symbol.** No martingale, no grid, no adding to
  losing trades, no bigger lot size after a loss.
- **Every trade gets a stop loss and take profit the moment it opens.**
  Send SL and TP with the order itself, never add them afterwards.
  After opening, the stop loss may only be moved in the trade's favour
  (break-even / trailing stop): never further away, never removed, and the
  take profit is never removed.

## Code style

- Comment the code in simple, plain English. The owner is learning, so
  explain *why* as well as *what*, and avoid jargon (or explain it).

## Building

- Compile with MetaEditor from the command line and fix until the result is
  **0 errors, 0 warnings**.
