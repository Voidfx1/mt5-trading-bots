//+------------------------------------------------------------------+
//|                                                     Breakout.mq5 |
//|      Strategy A: daily breakout trend following. DEMO only.      |
//+------------------------------------------------------------------+
//
// HOW THIS BOT WORKS (the short version)
// --------------------------------------
// 1. It only looks at DAILY candles, whatever timeframe the chart shows.
// 2. When a day closes, for each market it trades:
//      - the day closed ABOVE the highest high of the previous 20 days -> BUY
//      - the day closed BELOW the lowest low of the previous 20 days   -> SELL
//    This is "breakout" trend following: when price escapes its recent
//    range, it sometimes keeps going that way for weeks or months.
// 3. EXIT RULE (used instead of a take profit):
//      - a BUY closes when a day closes BELOW the lowest low of the previous 10 days
//      - a SELL closes when a day closes ABOVE the highest high of the previous 10 days
//    So a winning trade can run for as long as the trend lasts.
// 4. STOP LOSS: 2 x ATR(20) away from the entry, sent with the order.
//    ATR (Average True Range) = how far price has moved per day lately.
//    This bot never moves the stop loss.
// 5. The safety rules come from TradeSafety.mqh: demo only, 1% risk per
//    trade, one trade per symbol, 3% daily loss limit for the whole account,
//    messages to the Experts log and your phone, including a "CLOSED"
//    message for every trade that closes (result and why it closed).
// 6. MARKETS: leave "Markets" empty to trade only the chart's symbol (one
//    chart per market, like MyBot). Or list several symbols separated by
//    commas to trade them all from ONE chart; that's how all six markets
//    were tested together in one account.
//
// "Previous 20 days" means the 20 daily candles BEFORE the day that just
// closed, so the day being judged is never compared with itself.
//+------------------------------------------------------------------+
#property copyright   "MyBot"
#property version     "1.01"
#property description "Strategy A: daily breakout. Enter on a 20-day high/low close, exit on a 10-day low/high close."
#property description "Stop loss 2 x ATR(20). No take profit (exit rule). DEMO only unless AllowLiveTrading = true."

#include "TradeSafety.mqh"

//==================================================================
// INPUTS
//==================================================================
input group "Strategy (daily candles)"
input string Markets           = "";      // Symbols to trade, separated by commas (empty = this chart's symbol only)
input int    EntryDays         = 20;      // Enter when the day closes beyond the high/low of this many previous days
input int    ExitDays          = 10;      // Exit when the day closes beyond the opposite low/high of this many previous days
input int    ATRPeriod         = 20;      // ATR period (days) used for the stop loss
input double StopATRMultiplier = 2.0;     // Stop loss distance = ATR x this number

input group "Other"
input ulong  MagicNumber       = 20261201; // ID number stamped on this bot's trades

#define BOT_NAME "Breakout"

//==================================================================
// ONE ENTRY PER MARKET in each of these lists ("arrays").
// Entry number i in every list belongs to markets[i].
//==================================================================
string          markets[];          // symbol names
int             atrHandles[];       // ATR indicator for each market
datetime        nextAtrTry[];       // if a market has no price data yet: when to try creating its ATR again
datetime        lastDay[];          // opening time of the newest day already checked for an ENTRY
datetime        exitCheckedDay[];   // opening time of the newest day already checked for an EXIT
datetime        nextExitTry[];      // after a failed exit, don't try again before this time
bool            pendingSignal[];    // true while a signal waits because the market was closed
ENUM_ORDER_TYPE pendingType[];      // BUY or SELL for the waiting signal
double          pendingStop[];      // stop loss distance for the waiting signal
datetime        pendingDay[];       // the day the waiting signal belongs to
datetime        nextRetry[];        // don't retry the waiting signal before this time

//+------------------------------------------------------------------+
//| OnInit runs ONCE when the bot starts.                            |
//+------------------------------------------------------------------+
int OnInit()
{
   if(EntryDays < 1 || ExitDays < 1 || ATRPeriod < 1 || StopATRMultiplier <= 0.0)
   {
      Print(BOT_NAME, ": EntryDays, ExitDays and ATRPeriod must be 1 or more, and StopATRMultiplier above 0.");
      return INIT_PARAMETERS_INCORRECT;
   }

   int safety = SafetyInit(BOT_NAME, MagicNumber);
   if(safety != INIT_SUCCEEDED)
      return safety;

   if(!BuildMarketList())
      return INIT_PARAMETERS_INCORRECT;

   int count = ArraySize(markets);
   ArrayResize(atrHandles, count);
   ArrayResize(nextAtrTry, count);
   ArrayResize(lastDay, count);
   ArrayResize(exitCheckedDay, count);
   ArrayResize(nextExitTry, count);
   ArrayResize(pendingSignal, count);
   ArrayResize(pendingType, count);
   ArrayResize(pendingStop, count);
   ArrayResize(pendingDay, count);
   ArrayResize(nextRetry, count);

   string list = "";
   for(int i = 0; i < count; i++)
   {
      // If a market has no price data yet (for example its history starts
      // later than the others), MT5 can't create its ATR indicator. That
      // must not stop the bot: the market is simply skipped until its data
      // arrives, and the other markets carry on.
      atrHandles[i] = iATR(markets[i], PERIOD_D1, ATRPeriod);
      nextAtrTry[i] = 0;
      if(atrHandles[i] == INVALID_HANDLE)
         Print(BOT_NAME, ": no price data for ", markets[i], " yet (error ", GetLastError(),
               "). It will be skipped until its data arrives.");
      // Remember today's candle: we only act when the NEXT day starts,
      // never straight away on an old breakout.
      lastDay[i]        = iTime(markets[i], PERIOD_D1, 0);
      exitCheckedDay[i] = 0;
      nextExitTry[i]    = 0;
      pendingSignal[i]  = false;
      pendingType[i]    = ORDER_TYPE_BUY;
      pendingStop[i]    = 0.0;
      pendingDay[i]     = 0;
      nextRetry[i]      = 0;
      list += (i > 0 ? ", " : "") + markets[i];
      CloseReportWatch(markets[i]);         // report this bot's trades on this market when they close
   }

   // A timer as well as price ticks, so markets are checked even when the
   // chart's own symbol is quiet.
   EventSetTimer(60);

   PrintFormat("%s: started. Markets: %s. Account: %s. Entry: %d-day breakout, exit: %d-day, stop loss %.1f x ATR(%d), no take profit, risk %.2f%%, daily loss limit %s.",
               BOT_NAME, list, safetyAccountChecked ? AccountTypeText() : "not checked yet (waiting for connection)",
               EntryDays, ExitDays, StopATRMultiplier, ATRPeriod, RiskPercent,
               DailyLossLimitPercent > 0.0 ? DoubleToString(DailyLossLimitPercent, 2) + "%" : "off");

   // Report any of this bot's trades that closed while it was off.
   ReportClosedTrades();
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| OnDeinit runs ONCE when the bot is removed: tidy up.             |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   for(int i = 0; i < ArraySize(atrHandles); i++)
      if(atrHandles[i] != INVALID_HANDLE)
         IndicatorRelease(atrHandles[i]);
}

void OnTick()  { ProcessAllMarkets(); }
void OnTimer() { ProcessAllMarkets(); }

//+------------------------------------------------------------------+
//| Runs every time something happens to a trade or order on the     |
//| account. Used to report this bot's trades closing.               |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   ReportClosedTrades();
}

//+------------------------------------------------------------------+
//| Reads the Markets input into the markets[] list.                 |
//+------------------------------------------------------------------+
bool BuildMarketList()
{
   ArrayResize(markets, 0);
   string text = Markets;
   StringTrimLeft(text);
   StringTrimRight(text);

   if(text == "")
   {
      ArrayResize(markets, 1);
      markets[0] = _Symbol;                 // just this chart's symbol
      return true;
   }

   string parts[];
   int n = StringSplit(text, ',', parts);
   for(int p = 0; p < n; p++)
   {
      string symbol = parts[p];
      StringTrimLeft(symbol);
      StringTrimRight(symbol);
      if(symbol == "")
         continue;

      // A market listed twice would be checked twice: ignore the repeat.
      bool repeat = false;
      for(int j = 0; j < ArraySize(markets); j++)
         if(markets[j] == symbol)
            repeat = true;
      if(repeat)
         continue;

      // SymbolSelect also adds the symbol to Market Watch, so MT5 keeps its prices up to date.
      if(!SymbolSelect(symbol, true))
      {
         Print(BOT_NAME, ": unknown symbol '", symbol, "' in Markets. Check the exact name in Market Watch.");
         return false;
      }
      int k = ArraySize(markets);
      ArrayResize(markets, k + 1);
      markets[k] = symbol;
   }

   if(ArraySize(markets) == 0)
   {
      Print(BOT_NAME, ": no symbols found in Markets.");
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
//| Runs on every tick and every minute.                             |
//+------------------------------------------------------------------+
void ProcessAllMarkets()
{
   if(!SafetyAccountReady())
      return;                               // not connected yet, or not allowed to trade
   ReportClosedTradesOncePerMinute();       // safety net in case a close was missed while MT5 was offline
   for(int i = 0; i < ArraySize(markets); i++)
      ProcessMarket(i);
}

//+------------------------------------------------------------------+
//| Everything for ONE market: exit first, then entry.               |
//+------------------------------------------------------------------+
void ProcessMarket(const int i)
{
   string   symbol = markets[i];

   // No ATR indicator yet (no price data at start-up)? Try again, at most once an hour.
   if(atrHandles[i] == INVALID_HANDLE)
   {
      if(TimeCurrent() < nextAtrTry[i])
         return;
      atrHandles[i] = iATR(symbol, PERIOD_D1, ATRPeriod);
      if(atrHandles[i] == INVALID_HANDLE)
      {
         nextAtrTry[i] = TimeCurrent() + 3600;
         return;                            // still no data for this market: skip it for now
      }
      Print(BOT_NAME, ": price data for ", symbol, " has arrived, now watching it too.");
   }

   datetime today  = iTime(symbol, PERIOD_D1, 0);
   if(today == 0)
      return;                               // price data not loaded yet

   // --- 1. Exit rule for this bot's open trade -----------------------
   // Checked FIRST, so that when the trend turns the old trade is closed
   // before a new trade in the other direction is considered.
   if(today != exitCheckedDay[i] && TimeCurrent() >= nextExitTry[i])
      CheckExit(i, today);

   // --- 2. A signal waiting because the market was closed? -----------
   if(pendingSignal[i])
   {
      if(today == pendingDay[i])
      {
         if(TimeCurrent() >= nextRetry[i])
         {
            if(OpenTrade(symbol, pendingType[i], pendingStop[i], 0.0) == ATTEMPT_MARKET_CLOSED)
               nextRetry[i] = TimeCurrent() + RetrySeconds;   // still closed: try again later
            else
               pendingSignal[i] = false;                     // opened, or skipped (already reported)
         }
         return;
      }
      // A new day started and the market never let us in: the signal is out of date.
      pendingSignal[i] = false;
      PrintSkip(symbol, SideText(pendingType[i]),
                "the market was still closed when the next day started, so the signal is out of date");
   }

   // --- 3. Has a new day started? ------------------------------------
   if(lastDay[i] == 0)
   {
      lastDay[i] = today;                   // first time we see data: just remember this day
      return;
   }
   if(today == lastDay[i])
      return;                               // same day as last time: nothing new

   // --- 4. Read the day that just closed and the 20 days before it ---
   double lastClose = iClose(symbol, PERIOD_D1, 1);
   double highest = 0.0, lowest = 0.0;
   double atr[];
   if(lastClose <= 0.0 || !PreviousDaysRange(symbol, EntryDays, highest, lowest) ||
      !ReadIndicator(atrHandles[i], 1, atr))
      return;                               // data not ready: DON'T mark the day as done, retry next tick
   lastDay[i] = today;                      // this day is now handled

   bool buySignal  = lastClose > highest;
   bool sellSignal = lastClose < lowest;
   if(!buySignal && !sellSignal)
      return;                               // no breakout = no signal, nothing to print

   ENUM_ORDER_TYPE orderType = buySignal ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);

   // Already in THIS bot's trade in the same direction? Then this is just
   // the trend carrying on, not a new signal: note it in the log only.
   ulong own = FindOwnPosition(symbol);
   if(own > 0 && PositionSelectByTicket(own))
   {
      bool ownIsBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      if(ownIsBuy == buySignal)
      {
         Print(BOT_NAME, ": ", symbol, " closed at another ", EntryDays, "-day ", buySignal ? "high" : "low",
               " - already in this ", SideText(orderType), " trade, nothing to do.");
         return;
      }
   }

   Print(BOT_NAME, ": ", SideText(orderType), " signal on ", symbol, " - the day closed at ",
         DoubleToString(lastClose, digits), (buySignal ? ", above the " : ", below the "),
         EntryDays, "-day ", (buySignal ? "high (" : "low ("),
         DoubleToString(buySignal ? highest : lowest, digits), ").");

   double slDistance = atr[0] * StopATRMultiplier;
   if(OpenTrade(symbol, orderType, slDistance, 0.0) == ATTEMPT_MARKET_CLOSED)
   {
      // Remember the signal and try again later today.
      pendingSignal[i] = true;
      pendingType[i]   = orderType;
      pendingStop[i]   = slDistance;
      pendingDay[i]    = today;
      nextRetry[i]     = TimeCurrent() + RetrySeconds;
      Report(StringFormat("%s: WAITING - %s signal on %s, but the broker says the market is closed. Trying again every %d seconds until the day ends.",
                          BOT_NAME, SideText(orderType), symbol, RetrySeconds));
   }
}

//+------------------------------------------------------------------+
//| Exit rule for this bot's open trade on market i (if any).        |
//| A BUY closes when the last day closed below the lowest low of    |
//| the previous ExitDays days; a SELL when it closed above the      |
//| highest high.                                                    |
//+------------------------------------------------------------------+
void CheckExit(const int i, const datetime today)
{
   string symbol = markets[i];
   ulong  ticket = FindOwnPosition(symbol);
   if(ticket == 0 || !PositionSelectByTicket(ticket))
   {
      exitCheckedDay[i] = today;            // no trade of ours: nothing to check today
      return;
   }
   bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);

   double lastClose = iClose(symbol, PERIOD_D1, 1);
   double highest = 0.0, lowest = 0.0;
   if(lastClose <= 0.0 || !PreviousDaysRange(symbol, ExitDays, highest, lowest))
      return;                               // data not ready: try again next tick

   bool exitNow = isBuy ? (lastClose < lowest) : (lastClose > highest);
   if(!exitNow)
   {
      exitCheckedDay[i] = today;            // rule not met: check again tomorrow
      return;
   }

   int    digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   string reason = StringFormat("day closed at %s, %s the %d-day %s of %s",
                                DoubleToString(lastClose, digits), isBuy ? "below" : "above",
                                ExitDays, isBuy ? "low" : "high",
                                DoubleToString(isBuy ? lowest : highest, digits));
   if(CloseOwnTrade(symbol, ticket, reason))
      exitCheckedDay[i] = today;            // done for today
   else
      nextExitTry[i] = TimeCurrent() + RetrySeconds;   // couldn't close (e.g. market closed): try again later
}

//+------------------------------------------------------------------+
//| Highest high and lowest low of the `days` daily candles BEFORE   |
//| the day that just closed (candles 2 to days+1, counting the      |
//| candle still forming as 0). Returns false if data isn't ready.   |
//+------------------------------------------------------------------+
bool PreviousDaysRange(const string symbol, const int days, double &highest, double &lowest)
{
   double highs[], lows[];
   if(CopyHigh(symbol, PERIOD_D1, 2, days, highs) != days)
      return false;
   if(CopyLow(symbol, PERIOD_D1, 2, days, lows) != days)
      return false;
   highest = highs[ArrayMaximum(highs)];
   lowest  = lows[ArrayMinimum(lows)];
   return true;
}
//+------------------------------------------------------------------+
