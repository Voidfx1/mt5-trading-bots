//+------------------------------------------------------------------+
//|                                                     IndexDip.mq5 |
//|   Strategy B: buy short dips in a rising stock index. DEMO only. |
//+------------------------------------------------------------------+
//
// HOW THIS BOT WORKS (the short version)
// --------------------------------------
// Made for the S&P 500 index. It only looks at DAILY candles, whatever
// timeframe the chart shows, and it only ever BUYS.
//
// 1. BUY when a day closes with BOTH of these true:
//      - the close is ABOVE the 200-day simple moving average
//        (the plain average of the last 200 closes): the long-term trend is up;
//      - the 2-day RSI is BELOW 10: a sharp, short drop.
//        RSI ("Relative Strength Index") runs from 0 to 100 and measures how
//        strongly price has been rising or falling lately. A 2-day RSI under
//        10 means the last couple of days fell hard.
//    The idea: in a rising market, sharp short drops are often bought back.
// 2. EXIT RULE (used instead of a take profit): close the trade when a day
//    closes ABOVE the 5-day simple moving average (the bounce has happened).
// 3. STOP LOSS: 3 x ATR(14) below the entry, sent with the order. It never
//    moves. ATR (Average True Range) = how far price has moved per day lately.
// 4. The safety rules come from TradeSafety.mqh: demo only, 1% risk per
//    trade, one trade per symbol, 3% daily loss limit for the whole account,
//    messages to the Experts log and your phone, including a "CLOSED"
//    message for every trade that closes (result and why it closed).
//+------------------------------------------------------------------+
#property copyright   "MyBot"
#property version     "1.01"
#property description "Strategy B: S&P 500 dips. Buy above the 200-day SMA when RSI(2) < 10, exit above the 5-day SMA."
#property description "Stop loss 3 x ATR(14). No take profit (exit rule). Buys only. DEMO only unless AllowLiveTrading = true."

#include "TradeSafety.mqh"

//==================================================================
// INPUTS
//==================================================================
input group "Strategy (daily candles, buys only)"
input int    TrendSMAPeriod    = 200;     // Only buy when the day closes ABOVE this simple moving average
input int    RSIPeriod         = 2;       // RSI period (days)
input double RSIBuyBelow       = 10.0;    // Buy when the RSI closes BELOW this (a sharp short dip)
input int    ExitSMAPeriod     = 5;       // Exit when the day closes ABOVE this simple moving average
input int    ATRPeriod         = 14;      // ATR period (days) used for the stop loss
input double StopATRMultiplier = 3.0;     // Stop loss distance = ATR x this number

input group "Other"
input ulong  MagicNumber       = 20261202; // ID number stamped on this bot's trades

#define BOT_NAME "IndexDip"

//==================================================================
// GLOBAL VARIABLES
//==================================================================
int      trendSmaHandle = INVALID_HANDLE;
int      exitSmaHandle  = INVALID_HANDLE;
int      rsiHandle      = INVALID_HANDLE;
int      atrHandle      = INVALID_HANDLE;

datetime lastDay        = 0;      // opening time of the newest day already checked for an ENTRY
datetime exitCheckedDay = 0;      // opening time of the newest day already checked for an EXIT
datetime nextExitTry    = 0;      // after a failed exit, don't try again before this time

bool     pendingSignal  = false;  // true while a buy waits because the market was closed
double   pendingStop    = 0.0;    // stop loss distance for the waiting buy
datetime pendingDay     = 0;      // the day the waiting buy belongs to
datetime nextRetry      = 0;      // don't retry the waiting buy before this time

//+------------------------------------------------------------------+
//| OnInit runs ONCE when the bot starts.                            |
//+------------------------------------------------------------------+
int OnInit()
{
   if(TrendSMAPeriod < 1 || RSIPeriod < 1 || ExitSMAPeriod < 1 || ATRPeriod < 1 ||
      RSIBuyBelow <= 0.0 || RSIBuyBelow >= 100.0 || StopATRMultiplier <= 0.0)
   {
      Print(BOT_NAME, ": periods must be 1 or more, RSIBuyBelow between 0 and 100, and StopATRMultiplier above 0.");
      return INIT_PARAMETERS_INCORRECT;
   }

   int safety = SafetyInit(BOT_NAME, MagicNumber);
   if(safety != INIT_SUCCEEDED)
      return safety;

   // Indicators on DAILY candles. SMA = simple moving average of the closes.
   trendSmaHandle = iMA(_Symbol, PERIOD_D1, TrendSMAPeriod, 0, MODE_SMA, PRICE_CLOSE);
   exitSmaHandle  = iMA(_Symbol, PERIOD_D1, ExitSMAPeriod, 0, MODE_SMA, PRICE_CLOSE);
   rsiHandle      = iRSI(_Symbol, PERIOD_D1, RSIPeriod, PRICE_CLOSE);
   atrHandle      = iATR(_Symbol, PERIOD_D1, ATRPeriod);
   if(trendSmaHandle == INVALID_HANDLE || exitSmaHandle == INVALID_HANDLE ||
      rsiHandle == INVALID_HANDLE || atrHandle == INVALID_HANDLE)
   {
      Print(BOT_NAME, ": could not create the indicators. Error code ", GetLastError());
      return INIT_FAILED;
   }

   // Remember today's candle: we only act when the NEXT day starts.
   lastDay        = iTime(_Symbol, PERIOD_D1, 0);
   exitCheckedDay = 0;
   nextExitTry    = 0;
   pendingSignal  = false;

   // A timer as well as price ticks, so the bot still checks if ticks are slow.
   EventSetTimer(60);

   PrintFormat("%s: started on %s (daily candles, buys only). Account: %s. Buy: close above SMA(%d) and RSI(%d) below %.1f. Exit: close above SMA(%d). Stop loss %.1f x ATR(%d), no take profit, risk %.2f%%, daily loss limit %s.",
               BOT_NAME, _Symbol, safetyAccountChecked ? AccountTypeText() : "not checked yet (waiting for connection)",
               TrendSMAPeriod, RSIPeriod, RSIBuyBelow, ExitSMAPeriod, StopATRMultiplier, ATRPeriod, RiskPercent,
               DailyLossLimitPercent > 0.0 ? DoubleToString(DailyLossLimitPercent, 2) + "%" : "off");

   // Report this bot's trades on this symbol when they close, starting
   // with any that closed while the bot was off.
   CloseReportWatch(_Symbol);
   ReportClosedTrades();
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| OnDeinit runs ONCE when the bot is removed: tidy up.             |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(trendSmaHandle != INVALID_HANDLE) IndicatorRelease(trendSmaHandle);
   if(exitSmaHandle  != INVALID_HANDLE) IndicatorRelease(exitSmaHandle);
   if(rsiHandle      != INVALID_HANDLE) IndicatorRelease(rsiHandle);
   if(atrHandle      != INVALID_HANDLE) IndicatorRelease(atrHandle);
}

void OnTick()  { Process(); }
void OnTimer() { Process(); }

//+------------------------------------------------------------------+
//| Runs every time something happens to a trade or order on the     |
//| account. Used to report this bot's trades closing.               |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   ReportClosedTrades();
}

//+------------------------------------------------------------------+
//| Runs on every tick and every minute: exit first, then entry.     |
//+------------------------------------------------------------------+
void Process()
{
   if(!SafetyAccountReady())
      return;                               // not connected yet, or not allowed to trade
   ReportClosedTradesOncePerMinute();       // safety net in case a close was missed while MT5 was offline

   datetime today = iTime(_Symbol, PERIOD_D1, 0);
   if(today == 0)
      return;                               // price data not loaded yet

   // --- 1. Exit rule for this bot's open trade -----------------------
   if(today != exitCheckedDay && TimeCurrent() >= nextExitTry)
      CheckExit(today);

   // --- 2. A buy waiting because the market was closed? --------------
   if(pendingSignal)
   {
      if(today == pendingDay)
      {
         if(TimeCurrent() >= nextRetry)
         {
            if(OpenTrade(_Symbol, ORDER_TYPE_BUY, pendingStop, 0.0) == ATTEMPT_MARKET_CLOSED)
               nextRetry = TimeCurrent() + RetrySeconds;   // still closed: try again later
            else
               pendingSignal = false;                     // opened, or skipped (already reported)
         }
         return;
      }
      pendingSignal = false;
      PrintSkip(_Symbol, "BUY", "the market was still closed when the next day started, so the signal is out of date");
   }

   // --- 3. Has a new day started? ------------------------------------
   if(lastDay == 0)
   {
      lastDay = today;
      return;
   }
   if(today == lastDay)
      return;

   // --- 4. Read the day that just closed -------------------------------
   double lastClose = iClose(_Symbol, PERIOD_D1, 1);
   double trendSma[], rsi[], atr[];
   if(lastClose <= 0.0 || !ReadIndicator(trendSmaHandle, 1, trendSma) ||
      !ReadIndicator(rsiHandle, 1, rsi) || !ReadIndicator(atrHandle, 1, atr))
      return;                               // data not ready (for example fewer than 200 days so far): retry next tick
   lastDay = today;

   bool buySignal = (lastClose > trendSma[0]) && (rsi[0] < RSIBuyBelow);
   if(!buySignal)
      return;                               // no signal, nothing to print

   // Already in THIS bot's trade? Then there's nothing new to do.
   if(FindOwnPosition(_Symbol) > 0)
   {
      Print(BOT_NAME, ": another dip on ", _Symbol, " (RSI ", DoubleToString(rsi[0], 1),
            ") - already in this BUY trade, nothing to do.");
      return;
   }

   Print(BOT_NAME, ": BUY signal on ", _Symbol, " - the day closed at ", DoubleToString(lastClose, _Digits),
         ", above the ", TrendSMAPeriod, "-day SMA (", DoubleToString(trendSma[0], _Digits), "), and RSI(",
         RSIPeriod, ") is ", DoubleToString(rsi[0], 1), ", below ", DoubleToString(RSIBuyBelow, 1), ".");

   double slDistance = atr[0] * StopATRMultiplier;
   if(OpenTrade(_Symbol, ORDER_TYPE_BUY, slDistance, 0.0) == ATTEMPT_MARKET_CLOSED)
   {
      pendingSignal = true;
      pendingStop   = slDistance;
      pendingDay    = today;
      nextRetry     = TimeCurrent() + RetrySeconds;
      Report(StringFormat("%s: WAITING - BUY signal on %s, but the broker says the market is closed. Trying again every %d seconds until the day ends.",
                          BOT_NAME, _Symbol, RetrySeconds));
   }
}

//+------------------------------------------------------------------+
//| Exit rule: close this bot's BUY when the last day closed ABOVE   |
//| the 5-day simple moving average.                                 |
//+------------------------------------------------------------------+
void CheckExit(const datetime today)
{
   ulong ticket = FindOwnPosition(_Symbol);
   if(ticket == 0)
   {
      exitCheckedDay = today;               // no trade of ours: nothing to check today
      return;
   }

   double lastClose = iClose(_Symbol, PERIOD_D1, 1);
   double exitSma[];
   if(lastClose <= 0.0 || !ReadIndicator(exitSmaHandle, 1, exitSma))
      return;                               // data not ready: try again next tick

   if(lastClose <= exitSma[0])
   {
      exitCheckedDay = today;               // rule not met: check again tomorrow
      return;
   }

   string reason = StringFormat("day closed at %s, above the %d-day SMA of %s",
                                DoubleToString(lastClose, _Digits), ExitSMAPeriod, DoubleToString(exitSma[0], _Digits));
   if(CloseOwnTrade(_Symbol, ticket, reason))
      exitCheckedDay = today;
   else
      nextExitTry = TimeCurrent() + RetrySeconds;  // couldn't close (e.g. market closed): try again later
}
//+------------------------------------------------------------------+
