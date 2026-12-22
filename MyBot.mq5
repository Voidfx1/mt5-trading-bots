//+------------------------------------------------------------------+
//|                                                        MyBot.mq5 |
//|              My first Expert Advisor: a 20/50 EMA crossover bot. |
//|                              Built for learning on a DEMO account.|
//+------------------------------------------------------------------+
//
// HOW THIS BOT WORKS (the short version)
// --------------------------------------
// 1. It draws two moving averages in memory: a fast one (20 candles)
//    and a slow one (50 candles). "EMA" = Exponential Moving Average,
//    an average price that gives more weight to recent candles.
// 2. Every time a candle CLOSES, it looks at the last two closed candles:
//      - fast EMA went from below the slow EMA to above it  -> BUY signal
//      - fast EMA went from above the slow EMA to below it  -> SELL signal
// 3. Optional FILTERS can throw out weaker signals. Each one can be
//    switched on or off in the inputs:
//      - Trend filter: only BUY when price is above a long-term EMA (for
//        example the 200 EMA) and only SELL when it is below it.
//      - Trend strength filter: skip signals when ADX is low. ADX
//        ("Average Directional Index") measures how STRONG a trend is, not
//        its direction. Low ADX = price drifting sideways, which is when
//        crossover bots lose the most.
//      - Trading hours: only open trades during the busy hours of the day.
//        Switched OFF by default, so the bot trades round the clock.
// 4. Before trading it runs safety checks (demo account? already in a
//    trade on this symbol? daily loss limit reached? lot size possible?
//    ...). If any check fails it prints why and does nothing.
// 5. If everything is fine it opens ONE trade with a stop loss and take
//    profit attached straight away. The trade then closes on its own when
//    price hits either the stop loss or the take profit.
//    While the trade is open the bot can PROTECT it (optional):
//      - Break-even: once the trade is in profit by a set amount, the stop
//        loss is moved to the entry price (plus a little), so the trade can
//        no longer turn into a loss.
//      - Trailing stop: once the trade is well in profit, the stop loss
//        follows price at a distance, locking in more profit as price moves.
//    The stop loss is only ever moved in the trade's favour, never away.
// 6. Every trade opened, every trade closed and every signal skipped is
//    printed in the Experts log, and (if EnablePushNotifications is true)
//    also sent as a push notification to the MetaTrader 5 app on your
//    phone. The "OPENED" message also says WHY the trade was opened (the
//    main reason, in a few words), and a second line in the Experts log
//    gives the same reason with the actual numbers.
//    The "CLOSED" message says how the trade went (entry, close,
//    result in money and % of balance) and why it closed (take profit,
//    stop loss, break-even stop...). That part lives in TradeSafety.mqh,
//    shared with the other bots.
// 7. If a signal comes while the broker says the market is closed (for
//    example in the first minutes after the weekend), the bot doesn't throw
//    the signal away. It says it is WAITING and tries again every
//    RetrySeconds seconds until that candle ends. Every safety check runs
//    again on each try, and the stop loss and take profit are worked out
//    fresh from the price at that moment.
//
// SAFETY RULES BUILT IN
//   - Will not trade a real-money account unless AllowLiveTrading = true.
//     If MT5 isn't connected yet when the bot starts, it doesn't guess the
//     account type: it waits and checks as soon as MT5 connects.
//   - Only one open trade per symbol at a time.
//   - No martingale, no grid, no adding to losers. The lot size only
//     depends on your balance and the stop distance, so after a loss
//     (smaller balance) the next lot is the same size or SMALLER.
//   - Every trade is sent with its stop loss and take profit included.
//     Afterwards the stop loss can only move in the trade's favour
//     (break-even / trailing stop): never further away, never removed.
//   - Daily loss limit: after losing DailyLossLimitPercent of the balance
//     in one day, no new trades until the next day.
//
// RUNNING SEVERAL COPIES (one per chart, e.g. four different pairs)
//   - Each copy only opens and looks after trades on its OWN chart's
//     symbol, so copies on different pairs never touch each other's trades.
//   - The daily loss limit adds up the WHOLE account (every symbol), so
//     once the account as a whole is down that much, all copies stop
//     opening new trades for the day.
//   - All copies can use the same MagicNumber: their trades are told apart
//     by symbol.
//   - A shared "lock" per symbol makes sure that, even if two copies are
//     put on charts of the SAME symbol by mistake, they can never both
//     open a trade there at the same moment.
//
// "R" IN THIS FILE
//   1R = the distance from the entry price to the ORIGINAL stop loss, i.e.
//   the amount you risked. "Profit of 1R" means price has moved in your
//   favour by the same distance as your stop loss.
//+------------------------------------------------------------------+
#property copyright   "MyBot"
#property version     "1.24"
#property description "20/50 EMA crossover bot. One trade per symbol, fixed % risk, SL and TP on every trade."
#property description "Refuses to trade a real-money account unless AllowLiveTrading = true."

// CTrade is a helper from MetaTrader's standard library.
// It handles the fiddly details of sending buy and sell orders.
#include <Trade\Trade.mqh>

// The closed-trade report (one message whenever one of MyBot's trades
// closes) is shared with the other bots, in TradeSafety.mqh. MyBot has its
// own copy of the rest of that file's safety code, so the #define line asks
// for ONLY the closed-trade report part. That part uses MyBot's own
// Report() and LotDigits() functions further down this file.
#define TRADESAFETY_CLOSE_REPORT_ONLY
#include "TradeSafety.mqh"

//==================================================================
// INPUTS
// These show up in the "Inputs" tab when you attach the bot to a chart
// (or in the Strategy Tester), so you can change them without
// touching the code.
//==================================================================
input group "Safety"
input bool   AllowLiveTrading = false;    // Allow trading on a REAL-money account? (keep false while learning)

input group "Strategy"
input int    FastEMAPeriod    = 20;       // Fast EMA period (the quick line)
input int    SlowEMAPeriod    = 50;       // Slow EMA period (the slow line)

input group "Stop loss and take profit"
input int    ATRPeriod        = 14;       // ATR period (candles used to measure volatility)
input double ATRMultiplier    = 1.5;      // Stop loss distance = ATR x this number
input double RewardRatio      = 2.0;      // Take profit distance = stop loss distance x this number

input group "Risk"
input double RiskPercent      = 1.0;      // % of balance lost if the stop loss is hit
input double DailyLossLimitPercent = 3.0; // No new trades for the rest of the day after losing this % (0 = off)

// Defaults chosen from backtests on EURUSDm H1 (2024-2025, then checked on
// 2026): the trend filter and trading hours reduced losses in BOTH periods;
// the ADX filter did not help, so it starts switched off.
// Trading hours are switched OFF anyway (version 1.23, the owner's choice),
// so the bot can open trades at any hour, 24 hours a day. Keep in mind the
// tests above found fewer losses with them on: late at night fewer people
// trade, so the spread (the cost of each trade) is often wider. To bring the
// time limit back, set UseTradingHours = true.
input group "Filters (extra conditions a signal must pass)"
input int    TrendEMAPeriod   = 200;      // Trend filter: only BUY above / SELL below this EMA (0 = off, 200 is common)
input double ADXMinimum       = 0;        // Trend strength filter: skip signals when ADX is below this (0 = off, 20-25 is common)
input int    ADXPeriod        = 14;       // ADX period (candles used to measure trend strength)
input bool   UseTradingHours  = false;    // Only open trades between the hours below? (false = trade 24 hours; ignored on Daily and bigger charts)
input int    TradingStartHour = 7;        // First hour new trades may open (broker server time, 0-23)
input int    TradingEndHour   = 20;       // New trades stop at this hour (broker server time, 1-24)

input group "Protecting open trades"
input double BreakevenAtR     = 1.0;      // Move SL to break-even once profit reaches this many R (0 = off)
input double BreakevenLockR   = 0.1;      // ...placing it this many R past the entry, to cover costs
input double TrailingATRMultiplier = 0;   // Trailing stop: keep SL this many ATRs behind price (0 = off)
input double TrailingStartR   = 1.0;      // Trailing starts once profit reaches this many R

input group "Notifications"
input bool   EnablePushNotifications = true; // Send a phone notification for every trade opened / closed and signal skipped

input group "When the market is closed"
input int    RetrySeconds     = 60;       // If the market is closed when a signal comes, try again every this many seconds

input group "Other"
input ulong  MagicNumber      = 20261123; // ID number stamped on this bot's trades

//==================================================================
// GLOBAL VARIABLES
// These keep their values for as long as the bot is running.
//==================================================================
CTrade   trade;                           // Our order sender

// "Handles" are like ticket numbers MT5 gives us for each indicator.
// We use them later to ask for the indicator's values.
int      fastEmaHandle = INVALID_HANDLE;
int      slowEmaHandle = INVALID_HANDLE;
int      atrHandle     = INVALID_HANDLE;
int      trendEmaHandle = INVALID_HANDLE; // only created if the trend filter is on
int      adxHandle      = INVALID_HANDLE; // only created if the ADX filter is on

// Opening time of the candle we last moved the trailing stop on.
// The trailing stop is only moved once per candle, so it follows the
// trend calmly instead of reacting to every tiny price wiggle.
datetime lastTrailBarTime = 0;

// The original risk distance (1R) of the open trade, remembered so we
// don't have to look it up in the history on every tick.
ulong    riskCacheTicket   = 0;
double   riskCacheDistance = 0.0;

// After a failed stop loss change, wait until this time before trying again.
datetime nextModifyTime = 0;

// Opening time of the newest candle we have already dealt with.
// When a candle with a different opening time appears, we know the
// previous candle has just closed.
datetime lastBarTime   = 0;

// Becomes true once we have confirmed the account is allowed (demo, or
// AllowLiveTrading = true). Until then the bot does nothing at all.
bool     accountChecked = false;

// What happened when we tried to open a trade.
// (An "enum" is just a short list of named choices.)
enum TRADE_ATTEMPT
{
   ATTEMPT_FINISHED,        // the trade opened, or was skipped for good (the reason is already reported)
   ATTEMPT_MARKET_CLOSED    // the broker said the market is closed: worth trying again a bit later
};

// A signal that is waiting because the market was closed when it came.
// pendingSignal is true while we are waiting; the rest describes the signal.
bool            pendingSignal    = false;
ENUM_ORDER_TYPE pendingOrderType = ORDER_TYPE_BUY;  // BUY or SELL
double          pendingAtr       = 0.0;             // ATR value from the signal candle
string          pendingWhy       = "";              // why the signal is a trade (short, for the OPENED message)
string          pendingWhyDetail = "";              // the same reason with the numbers (Experts log only)
datetime        pendingBarTime   = 0;               // opening time of the candle the signal belongs to
datetime        nextRetryTime    = 0;               // don't try again before this time

//+------------------------------------------------------------------+
//| OnInit runs ONCE when the bot is attached to a chart.            |
//| We check the settings and set everything up here.                |
//+------------------------------------------------------------------+
int OnInit()
{
   // --- 1. Make sure the inputs make sense --------------------------
   if(FastEMAPeriod < 1 || SlowEMAPeriod < 1 || ATRPeriod < 1)
   {
      Print("MyBot: EMA and ATR periods must be 1 or more.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(FastEMAPeriod >= SlowEMAPeriod)
   {
      Print("MyBot: FastEMAPeriod must be smaller than SlowEMAPeriod.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(ATRMultiplier <= 0.0 || RewardRatio <= 0.0)
   {
      Print("MyBot: ATRMultiplier and RewardRatio must be bigger than 0.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(RiskPercent <= 0.0 || RiskPercent > 100.0)
   {
      Print("MyBot: RiskPercent must be between 0 and 100.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(RetrySeconds < 1)
   {
      Print("MyBot: RetrySeconds must be 1 or more.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(DailyLossLimitPercent < 0.0 || DailyLossLimitPercent > 100.0)
   {
      Print("MyBot: DailyLossLimitPercent must be between 0 (off) and 100.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(TrendEMAPeriod < 0 || ADXPeriod < 1 || ADXMinimum < 0.0 || ADXMinimum > 100.0)
   {
      Print("MyBot: TrendEMAPeriod must be 0 (off) or more, ADXPeriod 1 or more, and ADXMinimum between 0 (off) and 100.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(TradingStartHour < 0 || TradingStartHour > 23 || TradingEndHour < 1 || TradingEndHour > 24 ||
      TradingStartHour >= TradingEndHour)
   {
      Print("MyBot: TradingStartHour must be 0-23, TradingEndHour 1-24, and the start must be before the end.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(BreakevenAtR < 0.0 || BreakevenLockR < 0.0 || TrailingATRMultiplier < 0.0 || TrailingStartR < 0.0)
   {
      Print("MyBot: the break-even and trailing stop settings can't be negative.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(BreakevenAtR > 0.0 && BreakevenLockR >= BreakevenAtR)
   {
      // Otherwise the new stop loss would be on the wrong side of the current price.
      Print("MyBot: BreakevenLockR must be smaller than BreakevenAtR.");
      return INIT_PARAMETERS_INCORRECT;
   }

   // Forget any signal that was waiting before a restart. (When you change
   // the chart's timeframe MT5 restarts the bot but keeps these variables,
   // so we clear them by hand.)
   pendingSignal = false;

   // --- 2. Safety: refuse to run on a real-money account ------------
   // MT5 only knows for sure whether an account is demo or real once it is
   // connected to the broker. If it isn't connected yet (for example MT5 has
   // only just opened), we don't guess: OnTick does this check as soon as
   // the connection is ready, and no trade can happen before it passes.
   accountChecked = false;
   if(IsAccountInfoReady())
   {
      if(!CheckAccountType())
         return INIT_FAILED;                // real-money account: stop here
   }
   else
      Print("MyBot: MT5 is not connected to your broker yet, so the account type can't be checked. ",
            "The bot will wait and check it as soon as MT5 connects.");

   // --- 3. Check phone notifications are set up (if switched on) -----
   // Push notifications go to the MetaTrader 5 app on your phone. MT5 needs
   // your phone's MetaQuotes ID, entered in Tools > Options > Notifications.
   // (Not checked in the Strategy Tester, where notifications are never sent.)
   if(EnablePushNotifications && !MQLInfoInteger(MQL_TESTER))
   {
      if(!TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED) || !TerminalInfoInteger(TERMINAL_MQID))
         Print("MyBot: phone notifications are ON in the bot, but MT5 isn't set up to send them. ",
               "Go to Tools > Options > Notifications, tick 'Enable Push notifications' and enter your MetaQuotes ID.");
   }

   // --- 4. Create the indicators -----------------------------------
   // iMA = moving average. MODE_EMA = exponential. PRICE_CLOSE = use closing prices.
   fastEmaHandle = iMA(_Symbol, _Period, FastEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   slowEmaHandle = iMA(_Symbol, _Period, SlowEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   // iATR = Average True Range: roughly "how far price moves per candle" lately.
   atrHandle     = iATR(_Symbol, _Period, ATRPeriod);

   if(fastEmaHandle == INVALID_HANDLE || slowEmaHandle == INVALID_HANDLE || atrHandle == INVALID_HANDLE)
   {
      Print("MyBot: could not create the indicators. Error code ", GetLastError());
      return INIT_FAILED;
   }

   // The filter indicators are only created if their filter is switched on.
   trendEmaHandle = INVALID_HANDLE;
   adxHandle      = INVALID_HANDLE;
   if(TrendEMAPeriod > 0)
   {
      trendEmaHandle = iMA(_Symbol, _Period, TrendEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(trendEmaHandle == INVALID_HANDLE)
      {
         Print("MyBot: could not create the trend filter EMA. Error code ", GetLastError());
         return INIT_FAILED;
      }
   }
   if(ADXMinimum > 0.0)
   {
      adxHandle = iADX(_Symbol, _Period, ADXPeriod);
      if(adxHandle == INVALID_HANDLE)
      {
         Print("MyBot: could not create the ADX indicator. Error code ", GetLastError());
         return INIT_FAILED;
      }
   }

   // Forget anything remembered about an earlier trade.
   riskCacheTicket   = 0;
   riskCacheDistance = 0.0;
   nextModifyTime    = 0;

   // --- 5. Set up the order sender ---------------------------------
   trade.SetExpertMagicNumber(MagicNumber); // tag our trades with our ID
   trade.SetDeviationInPoints(10);          // accept up to 10 points of price movement while sending
   trade.SetTypeFillingBySymbol(_Symbol);   // use an order filling type this broker accepts

   // --- 6. Remember the current candle ----------------------------
   // We only want to act when the NEXT candle starts (meaning this one has
   // closed), not straight away on an old crossover.
   lastBarTime      = iTime(_Symbol, _Period, 0);
   lastTrailBarTime = lastBarTime;

   PrintFormat("MyBot: started on %s %s. Account: %s. EMA %d/%d, ATR %d x %.2f, reward %.2f x risk, risk %.2f%%.",
               _Symbol, EnumToString(_Period),
               accountChecked ? AccountTypeText() : "not checked yet (waiting for connection)",
               FastEMAPeriod, SlowEMAPeriod, ATRPeriod, ATRMultiplier, RewardRatio, RiskPercent);
   // A second line listing the extra features, so you can see at a glance what is switched on.
   Print("MyBot: trend filter ", (TrendEMAPeriod > 0 ? IntegerToString(TrendEMAPeriod) + " EMA" : "off"),
         " | ADX filter ", (ADXMinimum > 0.0 ? "min " + DoubleToString(ADXMinimum, 1) : "off"),
         " | trading hours ", (UseTradingHours ? StringFormat("%02d:00-%02d:00", TradingStartHour, TradingEndHour) : "off"),
         " | break-even ", (BreakevenAtR > 0.0 ? "at " + DoubleToString(BreakevenAtR, 2) + "R" : "off"),
         " | trailing stop ", (TrailingATRMultiplier > 0.0 ? DoubleToString(TrailingATRMultiplier, 2) + " x ATR" : "off"),
         " | daily loss limit ", (DailyLossLimitPercent > 0.0 ? DoubleToString(DailyLossLimitPercent, 2) + "%" : "off"), ".");

   // --- 7. Report closed trades -----------------------------------
   // From now on, whenever one of MyBot's trades on this symbol closes,
   // MyBot sends one "CLOSED" message about it (see TradeSafety.mqh).
   // The first look also reports any trade that closed while MyBot was off.
   CloseReportInit("MyBot", MagicNumber);
   CloseReportWatch(_Symbol);
   ReportClosedTrades();
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| OnDeinit runs ONCE when the bot is removed or the chart closes.  |
//| We hand the indicators back to MT5 to free up memory.            |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(fastEmaHandle != INVALID_HANDLE) IndicatorRelease(fastEmaHandle);
   if(slowEmaHandle != INVALID_HANDLE) IndicatorRelease(slowEmaHandle);
   if(atrHandle     != INVALID_HANDLE) IndicatorRelease(atrHandle);
   if(trendEmaHandle != INVALID_HANDLE) IndicatorRelease(trendEmaHandle);
   if(adxHandle      != INVALID_HANDLE) IndicatorRelease(adxHandle);
}

//+------------------------------------------------------------------+
//| OnTick runs EVERY time the price changes (a "tick").             |
//| Most ticks we do nothing: we only act right after a candle closes.|
//+------------------------------------------------------------------+
void OnTick()
{
   // --- 0. Account check, if it couldn't be done at startup ---------
   // This only runs until the check has passed once.
   if(!accountChecked)
   {
      if(!IsAccountInfoReady())
         return;                            // still not connected: keep waiting

      if(!CheckAccountType())
      {
         ExpertRemove();                    // real-money account: take the bot off the chart
         return;
      }
      Print("MyBot: connected. Account: ", AccountTypeText(), ". Now watching for signals.");
   }

   // --- 0b. Safety net for the closed-trade report -----------------
   // Closed trades are normally reported the moment they close (see
   // OnTradeTransaction below). Once a minute MyBot also looks, in case
   // MT5 wasn't connected at that moment.
   ReportClosedTradesOncePerMinute();

   // --- 1. Which candle are we on? ----------------------------------
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   if(currentBarTime == 0)
      return;                               // chart data not loaded yet; try again next tick

   // --- 1b. Look after any open trade (break-even / trailing stop) ---
   // Break-even is checked on every tick; the trailing stop only once per
   // new candle.
   bool firstTickOfCandle = (currentBarTime != lastTrailBarTime);
   lastTrailBarTime = currentBarTime;
   ManageOpenTrades(firstTickOfCandle);

   // --- 2. Is a signal waiting because the market was closed? -------
   if(pendingSignal)
   {
      if(currentBarTime == pendingBarTime)
      {
         // Still the same candle as the signal: try again once enough time has passed.
         if(TimeCurrent() >= nextRetryTime)
            RetryPendingSignal();
         return;                            // no new candle yet, so nothing else to do
      }

      // A new candle has started and the market never let us in. The old
      // signal is out of date now, so we drop it and look at the new candle.
      pendingSignal = false;
      PrintSkip(SideText(pendingOrderType),
                "the market was still closed when the next candle started, so the signal is out of date");
   }

   // --- 3. Has a new candle started? --------------------------------
   if(lastBarTime == 0)
   {
      lastBarTime = currentBarTime;         // first time we see data: just remember this candle
      return;
   }

   if(currentBarTime == lastBarTime)
      return;                               // still the same candle: nothing to do

   // --- 4. A candle just closed. Read the indicator values ----------
   // We read the last 2 CLOSED candles. In these arrays:
   //   [0] = the candle that just closed
   //   [1] = the candle before that
   double fastEma[], slowEma[], atr[], adx[], trendEma[];
   if(!ReadIndicator(fastEmaHandle, 2, fastEma) ||
      !ReadIndicator(slowEmaHandle, 2, slowEma) ||
      !ReadIndicator(atrHandle,     1, atr))
      return;                               // data not ready: DON'T mark the candle as done, retry next tick

   // The filter indicators, only if their filter is switched on.
   if(adxHandle != INVALID_HANDLE && !ReadIndicator(adxHandle, 1, adx))
      return;
   if(trendEmaHandle != INVALID_HANDLE && !ReadIndicator(trendEmaHandle, 1, trendEma))
      return;

   lastBarTime = currentBarTime;            // this candle is now handled

   // --- 5. Did the EMAs cross? --------------------------------------
   // Crossed UP:   fast was at/below slow before, and is above slow now.
   // Crossed DOWN: fast was at/above slow before, and is below slow now.
   bool crossedUp   = (fastEma[1] <= slowEma[1]) && (fastEma[0] > slowEma[0]);
   bool crossedDown = (fastEma[1] >= slowEma[1]) && (fastEma[0] < slowEma[0]);

   if(!crossedUp && !crossedDown)
      return;                               // no cross = no signal, so nothing to print

   ENUM_ORDER_TYPE orderType = crossedUp ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

   // --- 6. Does the signal pass the filters that are switched on? ---
   string whyNot = "";
   if(!PassesFilters(orderType, adx, trendEma, whyNot))
   {
      PrintSkip(SideText(orderType), whyNot);
      return;
   }

   // --- 7. Write down WHY this is a trade -----------------------------
   // Done now, while the numbers that made the decision are still at hand,
   // so the OPENED message can say exactly why the trade was opened.
   string why       = "";
   string whyDetail = "";
   DescribeSignal(orderType, fastEma, slowEma, trendEma, adx, currentBarTime, why, whyDetail);

   HandleSignal(orderType, atr[0], currentBarTime, why, whyDetail);
}

//+------------------------------------------------------------------+
//| OnTradeTransaction runs every time something happens to a trade  |
//| or order on the account (opened, changed, closed...), whoever    |
//| did it. MyBot only uses it to report its own trades closing.     |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   ReportClosedTrades();
}

//+------------------------------------------------------------------+
//| Checks the optional filters. Returns false (and fills in whyNot) |
//| if the signal should be skipped. Filters that are switched off   |
//| always pass.                                                     |
//+------------------------------------------------------------------+
bool PassesFilters(const ENUM_ORDER_TYPE orderType, const double &adx[], const double &trendEma[], string &whyNot)
{
   bool isBuy = (orderType == ORDER_TYPE_BUY);

   // Trend filter: trade only in the direction of the long-term trend.
   // We compare the close of the candle that just finished with the long EMA.
   if(trendEmaHandle != INVALID_HANDLE)
   {
      double lastClose = iClose(_Symbol, _Period, 1);
      if(isBuy && lastClose <= trendEma[0])
      {
         whyNot = StringFormat("price (%s) is below the %d EMA (%s), so the long-term trend is down",
                               DoubleToString(lastClose, _Digits), TrendEMAPeriod, DoubleToString(trendEma[0], _Digits));
         return false;
      }
      if(!isBuy && lastClose >= trendEma[0])
      {
         whyNot = StringFormat("price (%s) is above the %d EMA (%s), so the long-term trend is up",
                               DoubleToString(lastClose, _Digits), TrendEMAPeriod, DoubleToString(trendEma[0], _Digits));
         return false;
      }
   }

   // Trend strength filter: skip when the market is drifting sideways.
   if(adxHandle != INVALID_HANDLE && adx[0] < ADXMinimum)
   {
      whyNot = StringFormat("the trend is too weak (ADX %.1f is below %.1f)", adx[0], ADXMinimum);
      return false;
   }

   // Trading hours: only on charts smaller than Daily. (A daily candle
   // always starts at the same hour, so the filter would block everything.)
   if(UseTradingHours && PeriodSeconds(_Period) < PeriodSeconds(PERIOD_D1))
   {
      MqlDateTime now;
      TimeToStruct(TimeCurrent(), now);
      if(now.hour < TradingStartHour || now.hour >= TradingEndHour)
      {
         whyNot = StringFormat("it is %02d:%02d server time, outside the trading hours (%02d:00-%02d:00)",
                               now.hour, now.min, TradingStartHour, TradingEndHour);
         return false;
      }
   }

   return true;
}

//+------------------------------------------------------------------+
//| Deals with a fresh signal: tries to open the trade, and if the   |
//| market is closed, remembers the signal so OnTick can try again.  |
//+------------------------------------------------------------------+
void HandleSignal(const ENUM_ORDER_TYPE orderType, const double atrValue, const datetime barTime,
                  const string why, const string whyDetail)
{
   if(TryOpenTrade(orderType, atrValue, why, whyDetail) != ATTEMPT_MARKET_CLOSED)
      return;                               // opened, or skipped for good (already reported)

   // The market is closed right now. Remember the signal and try again later.
   pendingSignal    = true;
   pendingOrderType = orderType;
   pendingAtr       = atrValue;
   pendingWhy       = why;
   pendingWhyDetail = whyDetail;
   pendingBarTime   = barTime;
   nextRetryTime    = TimeCurrent() + RetrySeconds;

   Report(StringFormat("MyBot: WAITING - %s signal on %s, but the broker says the market is closed. " +
                       "Trying again every %d seconds until this candle ends.",
                       SideText(orderType), _Symbol, RetrySeconds));
}

//+------------------------------------------------------------------+
//| Tries the waiting signal again. Stops waiting once the trade     |
//| opens, or is skipped for any reason other than "market closed".  |
//+------------------------------------------------------------------+
void RetryPendingSignal()
{
   if(TryOpenTrade(pendingOrderType, pendingAtr, pendingWhy, pendingWhyDetail) == ATTEMPT_MARKET_CLOSED)
      nextRetryTime = TimeCurrent() + RetrySeconds;   // still closed: wait, then try again
   else
      pendingSignal = false;                          // done: opened, or skipped (already reported)
}

//+------------------------------------------------------------------+
//| Runs all the safety checks, then opens a trade if they all pass. |
//| Prints exactly one line: either "OPENED" or "SKIPPED" + reason.  |
//| The one exception: if the broker says the market is closed, it   |
//| prints nothing and returns ATTEMPT_MARKET_CLOSED, so the caller  |
//| can decide to try again later.                                   |
//+------------------------------------------------------------------+
TRADE_ATTEMPT TryOpenTrade(const ENUM_ORDER_TYPE orderType, const double atrValue,
                           const string why, const string whyDetail)
{
   bool   isBuy = (orderType == ORDER_TYPE_BUY);
   string side  = SideText(orderType);

   // --- Check 1: connected, and the real-money safety rule ---------
   // Checked again before EVERY trade, using fresh account details.
   if(!IsAccountInfoReady())
   {
      PrintSkip(side, "MT5 is not connected to the broker, so the account type can't be confirmed");
      return ATTEMPT_FINISHED;
   }
   if(!IsAccountAllowed())
   {
      PrintSkip(side, "this is a " + AccountTypeText() + " account and AllowLiveTrading is false");
      return ATTEMPT_FINISHED;
   }

   // --- Check 2: is automated trading switched on? ------------------
   // (Skipped in the Strategy Tester, where these switches don't apply.)
   if(!MQLInfoInteger(MQL_TESTER))
   {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      {
         PrintSkip(side, "the 'Algo Trading' button in the MT5 toolbar is turned off");
         return ATTEMPT_FINISHED;
      }
      if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
      {
         PrintSkip(side, "'Allow Algo Trading' is not ticked in this bot's settings");
         return ATTEMPT_FINISHED;
      }
   }

   // --- Check 2b: daily loss limit ------------------------------------
   string limitReason = "";
   if(DailyLossLimitReached(limitReason))
   {
      PrintSkip(side, limitReason);
      return ATTEMPT_FINISHED;
   }

   // --- Take this symbol's lock -------------------------------------
   // Several copies of MyBot can run at once, one per chart. Normally each
   // copy has its own symbol. But if two copies were ever put on charts of
   // the SAME symbol (easy to do by mistake), both could see "no trade open"
   // at the very same moment and both open one, breaking the
   // one-trade-per-symbol rule. So a copy must first take the symbol's lock,
   // which only one copy can hold at a time, and hand it back when done.
   // Copies on DIFFERENT symbols use different locks and never wait for
   // each other.
   if(!TakeSymbolLock())
   {
      PrintSkip(side, "another copy of MyBot is opening a trade on " + _Symbol + " right now");
      return ATTEMPT_FINISHED;
   }
   TRADE_ATTEMPT outcome = CheckAndSendOrder(orderType, atrValue, why, whyDetail);
   ReleaseSymbolLock();
   return outcome;
}

//+------------------------------------------------------------------+
//| The rest of TryOpenTrade: the checks that must not be interrupted|
//| by another copy on the same symbol, then sending the order.      |
//| Only called while this copy holds the symbol's lock.             |
//+------------------------------------------------------------------+
TRADE_ATTEMPT CheckAndSendOrder(const ENUM_ORDER_TYPE orderType, const double atrValue,
                                const string why, const string whyDetail)
{
   bool   isBuy = (orderType == ORDER_TYPE_BUY);
   string side  = SideText(orderType);

   // --- Check 3: only one trade at a time on this symbol ------------
   if(HasOpenPositionOnSymbol())
   {
      PrintSkip(side, "a trade is already open on " + _Symbol);
      return ATTEMPT_FINISHED;
   }

   // --- Check 4: the ATR value must be usable -----------------------
   if(atrValue <= 0.0)
   {
      PrintSkip(side, "the ATR value is zero, so a stop loss can't be worked out");
      return ATTEMPT_FINISHED;
   }

   // --- Work out entry, stop loss and take profit prices -----------
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
   {
      PrintSkip(side, "could not get the current price");
      return ATTEMPT_FINISHED;
   }

   double slDistance = atrValue * ATRMultiplier;   // e.g. 1.5 x ATR
   double tpDistance = slDistance * RewardRatio;   // e.g. 2 x the stop distance

   // A BUY opens at the Ask price; its SL goes BELOW and its TP goes ABOVE.
   // A SELL opens at the Bid price; its SL goes ABOVE and its TP goes BELOW.
   double entry = isBuy ? tick.ask : tick.bid;
   double sl    = isBuy ? entry - slDistance : entry + slDistance;
   double tp    = isBuy ? entry + tpDistance : entry - tpDistance;
   sl = RoundToTick(sl);
   tp = RoundToTick(tp);

   // --- Check 5: broker's minimum stop distance ---------------------
   // Brokers don't let you put the SL or TP too close to the current price.
   // A BUY closes at the Bid price, a SELL closes at the Ask price, so the
   // distances are measured from there.
   double minDistance = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double closePrice  = isBuy ? tick.bid : tick.ask;
   double slGap       = isBuy ? closePrice - sl : sl - closePrice;
   double tpGap       = isBuy ? tp - closePrice : closePrice - tp;
   if(slGap <= minDistance || tpGap <= minDistance)
   {
      PrintSkip(side, "the stop loss or take profit would be closer to price than the broker allows");
      return ATTEMPT_FINISHED;
   }

   // --- Check 6: work out a lot size that risks RiskPercent ---------
   string whyNot      = "";
   double moneyAtRisk = 0.0;
   double lots        = CalculateLotSize(orderType, entry, sl, moneyAtRisk, whyNot);
   if(lots <= 0.0)
   {
      PrintSkip(side, whyNot);
      return ATTEMPT_FINISHED;
   }

   // --- Check 7: is there enough free margin for this trade? --------
   // "Margin" is the deposit the broker holds while a trade is open.
   double marginNeeded = 0.0;
   if(!OrderCalcMargin(orderType, _Symbol, lots, entry, marginNeeded))
   {
      PrintSkip(side, "could not work out the margin needed (error " + IntegerToString(GetLastError()) + ")");
      return ATTEMPT_FINISHED;
   }
   if(marginNeeded > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      PrintSkip(side, "not enough free margin for " + LotsToString(lots) + " lots");
      return ATTEMPT_FINISHED;
   }

   // --- All checks passed: send the order WITH stop loss and take profit --
   string comment = "MyBot " + side;
   bool   sent    = isBuy ? trade.Buy(lots,  _Symbol, entry, sl, tp, comment)
                          : trade.Sell(lots, _Symbol, entry, sl, tp, comment);

   uint result = trade.ResultRetcode();
   bool worked = sent && (result == TRADE_RETCODE_DONE ||
                          result == TRADE_RETCODE_DONE_PARTIAL ||
                          result == TRADE_RETCODE_PLACED);
   if(!worked)
   {
      // "Market closed" is worth trying again later (for example the first
      // minutes after the weekend), so we don't report it as a skip here.
      if(result == TRADE_RETCODE_MARKET_CLOSED)
         return ATTEMPT_MARKET_CLOSED;

      PrintSkip(side, "the broker rejected the order: " + trade.ResultRetcodeDescription() +
                      " (code " + IntegerToString((int)result) + ")");
      return ATTEMPT_FINISHED;
   }

   // MT5 can take a moment to add a new trade to its list of open trades.
   // Wait for it (at most 3 seconds) before the lock is handed back, so
   // another copy asking "is a trade already open here?" gets the right answer.
   for(int i = 0; i < 30 && !HasOpenPositionOnSymbol(); i++)
      Sleep(100);

   // The real fill price can differ a little from the price we asked for.
   double filledAt = trade.ResultPrice();
   if(filledAt <= 0.0)
      filledAt = entry;

   // The real risk is usually a little UNDER RiskPercent, because we round the
   // lot size down. Show the real figure so the message is honest.
   double actualRiskPercent = moneyAtRisk / AccountInfoDouble(ACCOUNT_BALANCE) * 100.0;

   // The main reason goes at the end of the OPENED message, so it reaches
   // your phone too. It is kept short because a phone notification can
   // only hold 255 characters.
   Report(StringFormat("MyBot: OPENED %s %s lots on %s at %s | SL %s | TP %s | risk %.2f %s (%.2f%% of balance) | why: %s",
                       side, LotsToString(lots), _Symbol,
                       DoubleToString(filledAt, _Digits), DoubleToString(sl, _Digits), DoubleToString(tp, _Digits),
                       moneyAtRisk, AccountInfoString(ACCOUNT_CURRENCY), actualRiskPercent, why));

   // The same reason with the actual numbers, plus how the stop loss and
   // take profit were placed. Experts log only (too long for the phone).
   Print(whyDetail);
   Print(StringFormat("MyBot: WHY these prices - the stop loss is %s away from the entry (%.2f x ATR(%d) of %s, " +
                      "how far price has been moving per candle lately). The take profit is %.2f x that distance. " +
                      "The lot size makes hitting the stop loss lose about %.2f%% of the balance.",
                      DoubleToString(MathAbs(entry - sl), _Digits), ATRMultiplier, ATRPeriod, DoubleToString(atrValue, _Digits),
                      RewardRatio, actualRiskPercent));
   return ATTEMPT_FINISHED;
}

//+------------------------------------------------------------------+
//| Looks after this bot's open trades on this symbol: moves the     |
//| stop loss to break-even and/or trails it behind price.           |
//| firstTickOfCandle = true on the first tick of a new candle (the  |
//| trailing stop only moves then).                                  |
//+------------------------------------------------------------------+
void ManageOpenTrades(const bool firstTickOfCandle)
{
   if(BreakevenAtR <= 0.0 && TrailingATRMultiplier <= 0.0)
      return;                               // both features switched off
   if(!AlgoTradingAllowed())
      return;                               // can't change trades while Algo Trading is off
   if(TimeCurrent() < nextModifyTime)
      return;                               // a recent change failed: wait a little before trying again

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);  // also "selects" the position so we can read it
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;                          // another symbol: not ours to manage
      if((ulong)PositionGetInteger(POSITION_MAGIC) != MagicNumber)
         continue;                          // opened by hand or by another bot: leave it alone
      ManageOneTrade(ticket, firstTickOfCandle);
   }
}

//+------------------------------------------------------------------+
//| Break-even and trailing stop for ONE trade (already selected).   |
//| The stop loss only ever moves in the trade's favour.             |
//+------------------------------------------------------------------+
void ManageOneTrade(const ulong ticket, const bool firstTickOfCandle)
{
   bool   isBuy     = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double currentSL = PositionGetDouble(POSITION_SL);
   double currentTP = PositionGetDouble(POSITION_TP);
   double volume    = PositionGetDouble(POSITION_VOLUME);
   long   positionId = PositionGetInteger(POSITION_IDENTIFIER);

   // 1R = how far the ORIGINAL stop loss was from the entry price.
   double risk = OriginalRiskDistance(ticket, positionId, openPrice, currentSL, isBuy);
   if(risk <= 0.0)
      return;

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   // A BUY would close at the Bid price, a SELL at the Ask price.
   double price          = isBuy ? tick.bid : tick.ask;
   double profitDistance = isBuy ? price - openPrice : openPrice - price;

   double newSL = currentSL;
   string what  = "";

   // --- Break-even: once profit reaches BreakevenAtR, move the SL to
   //     the entry price plus a little (BreakevenLockR) to cover costs.
   if(BreakevenAtR > 0.0 && profitDistance >= BreakevenAtR * risk)
   {
      double breakevenSL = isBuy ? openPrice + BreakevenLockR * risk
                                 : openPrice - BreakevenLockR * risk;
      if(IsBetterStop(isBuy, breakevenSL, newSL))
      {
         newSL = breakevenSL;
         what  = "break-even";
      }
   }

   // --- Trailing stop: once profit reaches TrailingStartR, keep the SL
   //     TrailingATRMultiplier x ATR behind price. Only checked once per
   //     candle, using the ATR of the candle that just closed.
   if(firstTickOfCandle && TrailingATRMultiplier > 0.0 && profitDistance >= TrailingStartR * risk)
   {
      double atr[];
      if(ReadIndicator(atrHandle, 1, atr) && atr[0] > 0.0)
      {
         double trailSL = isBuy ? price - atr[0] * TrailingATRMultiplier
                                : price + atr[0] * TrailingATRMultiplier;
         if(IsBetterStop(isBuy, trailSL, newSL))
         {
            newSL = trailSL;
            what  = "trailing stop";
         }
      }
   }

   newSL = RoundToTick(newSL);
   if(!IsBetterStop(isBuy, newSL, currentSL))
      return;                               // nothing to improve

   // The broker won't accept a stop loss too close to the current price.
   // If it's too close we simply try again on a later tick.
   double minDistance = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double gap         = isBuy ? price - newSL : newSL - price;
   if(gap <= minDistance)
      return;

   // "Freeze level": when price is very close to the current SL or TP, the
   // broker doesn't allow any changes. Try again later in that case too.
   double freeze = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   if(freeze > 0.0 && (MathAbs(price - currentSL) <= freeze || MathAbs(price - currentTP) <= freeze))
      return;

   if(!trade.PositionModify(ticket, newSL, currentTP))   // the take profit stays where it was
   {
      Print("MyBot: could not move the stop loss (", trade.ResultRetcodeDescription(),
            "). Will try again in ", RetrySeconds, " seconds.");
      nextModifyTime = TimeCurrent() + RetrySeconds;
      return;
   }

   // How much money the trade now makes if price comes back to the new SL.
   double lockedIn = 0.0;
   if(!OrderCalcProfit(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, volume, openPrice, newSL, lockedIn))
      lockedIn = 0.0;

   string message = StringFormat("MyBot: MOVED stop loss (%s) on %s %s: SL %s -> %s. If price comes back, this trade now closes at about %+.2f %s.",
                                 what, SideText(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL), _Symbol,
                                 DoubleToString(currentSL, _Digits), DoubleToString(newSL, _Digits),
                                 lockedIn, AccountInfoString(ACCOUNT_CURRENCY));
   // Break-even happens once per trade, so it also goes to your phone.
   // The trailing stop can move often, so it only goes in the log.
   if(what == "break-even")
      Report(message);
   else
      Print(message);
}

//+------------------------------------------------------------------+
//| The trade's ORIGINAL risk distance (1R): entry price to the stop |
//| loss it was opened with. Read from the trade history (the order  |
//| that opened the trade), because the current stop loss may have   |
//| been moved already. Remembered for the open trade.               |
//+------------------------------------------------------------------+
double OriginalRiskDistance(const ulong ticket, const long positionId, const double openPrice,
                            const double currentSL, const bool isBuy)
{
   if(ticket == riskCacheTicket && riskCacheDistance > 0.0)
      return riskCacheDistance;

   double risk = 0.0;
   if(HistorySelectByPosition(positionId))
   {
      // The orders of this trade, oldest first. The first one with a
      // stop loss is the order that opened the trade.
      for(int i = 0; i < HistoryOrdersTotal(); i++)
      {
         ulong  orderTicket = HistoryOrderGetTicket(i);
         double orderSL     = HistoryOrderGetDouble(orderTicket, ORDER_SL);
         if(orderSL > 0.0)
         {
            risk = MathAbs(openPrice - orderSL);
            break;
         }
      }
   }

   // Backup plan if the history isn't available: if the current stop loss
   // is still on the losing side, it hasn't been moved yet, so use it.
   if(risk <= 0.0 && currentSL > 0.0 && ((isBuy && currentSL < openPrice) || (!isBuy && currentSL > openPrice)))
      risk = openPrice > currentSL ? openPrice - currentSL : currentSL - openPrice;

   if(risk > 0.0)
   {
      riskCacheTicket   = ticket;
      riskCacheDistance = risk;
   }
   return risk;
}

//+------------------------------------------------------------------+
//| True if candidateSL protects the trade MORE than currentSL:      |
//| higher for a BUY, lower for a SELL. (0 means "no stop loss".)    |
//+------------------------------------------------------------------+
bool IsBetterStop(const bool isBuy, const double candidateSL, const double currentSL)
{
   if(currentSL <= 0.0)
      return true;
   double tolerance = _Point / 2.0;         // ignore differences smaller than half a point
   return isBuy ? (candidateSL > currentSL + tolerance)
                : (candidateSL < currentSL - tolerance);
}

//+------------------------------------------------------------------+
//| Daily loss limit. Adds up today's closed trades (profit, swap,   |
//| commission and fees) plus any open trades' current profit/loss,  |
//| for the WHOLE account (trades you opened by hand count too).     |
//| Returns true (and fills in whyNot) if today's loss has reached   |
//| DailyLossLimitPercent of the balance the day started with.       |
//| "Today" starts at midnight broker server time.                   |
//+------------------------------------------------------------------+
bool DailyLossLimitReached(string &whyNot)
{
   if(DailyLossLimitPercent <= 0.0)
      return false;                         // switched off

   datetime now      = TimeCurrent();
   datetime dayStart = now - (now % 86400); // 86400 seconds = 1 day

   // Closed trades today.
   double closedToday = 0.0;
   if(HistorySelect(dayStart, now + 60))
   {
      for(int i = 0; i < HistoryDealsTotal(); i++)
      {
         ulong deal = HistoryDealGetTicket(i);
         long  type = HistoryDealGetInteger(deal, DEAL_TYPE);
         if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL)
            continue;                       // skip deposits, withdrawals and other non-trades
         closedToday += HistoryDealGetDouble(deal, DEAL_PROFIT) +
                        HistoryDealGetDouble(deal, DEAL_SWAP) +
                        HistoryDealGetDouble(deal, DEAL_COMMISSION) +
                        HistoryDealGetDouble(deal, DEAL_FEE);
      }
   }

   // Trades still open (their profit or loss right now).
   double openNow = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) > 0)
         openNow += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }

   double startBalance = AccountInfoDouble(ACCOUNT_BALANCE) - closedToday;
   if(startBalance <= 0.0)
      return false;

   double lossPercent = -(closedToday + openNow) / startBalance * 100.0;
   if(lossPercent < DailyLossLimitPercent)
      return false;

   whyNot = StringFormat("the daily loss limit is reached (down %.2f%% today, limit %.2f%%), so no new trades until tomorrow",
                         lossPercent, DailyLossLimitPercent);
   return true;
}

//+------------------------------------------------------------------+
//| True if the bot is allowed to send or change trades right now:   |
//| the "Algo Trading" button is on and "Allow Algo Trading" is      |
//| ticked in the bot's settings. (Always true in the Tester.)       |
//+------------------------------------------------------------------+
bool AlgoTradingAllowed()
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;
   return TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && MQLInfoInteger(MQL_TRADE_ALLOWED) != 0;
}

//+------------------------------------------------------------------+
//| Works out the lot size so that hitting the stop loss loses       |
//| RiskPercent of the balance.                                      |
//| Returns 0 (and fills in whyNot) if no valid lot size exists.     |
//+------------------------------------------------------------------+
double CalculateLotSize(const ENUM_ORDER_TYPE orderType, const double entry, const double sl,
                        double &moneyAtRisk, string &whyNot)
{
   // How much money are we willing to lose on this trade?
   // Example: balance 10,000 and RiskPercent 1  ->  100.
   double balance   = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskMoney = balance * RiskPercent / 100.0;

   // How much would ONE full lot lose if price went from entry to the stop loss?
   // OrderCalcProfit asks MT5 to work this out, including any currency conversion.
   // The answer is negative (a loss), so we take the positive size of it.
   double profitOneLot = 0.0;
   if(!OrderCalcProfit(orderType, _Symbol, 1.0, entry, sl, profitOneLot))
   {
      whyNot = "could not work out the loss per lot (error " + IntegerToString(GetLastError()) + ")";
      return 0.0;
   }
   double lossOneLot = MathAbs(profitOneLot);
   if(lossOneLot <= 0.0)
   {
      whyNot = "the loss per lot came out as zero";
      return 0.0;
   }

   // Ideal lot size. Example: willing to lose 100, one lot would lose 500 -> 0.2 lots.
   double idealLots = riskMoney / lossOneLot;

   // The broker's lot size rules for this symbol.
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);   // smallest allowed, e.g. 0.01
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);   // biggest allowed, e.g. 100
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);  // lots go up in steps of e.g. 0.01
   if(lotStep <= 0.0)
   {
      whyNot = "the broker's lot step for " + _Symbol + " is not valid";
      return 0.0;
   }

   // Round DOWN to the lot step. Rounding down means we never risk MORE than
   // RiskPercent. (The tiny 0.0000001 stops computer maths turning 3.0 into 2.9999999.)
   double lots = MathFloor(idealLots / lotStep + 0.0000001) * lotStep;

   // Never go above the broker's maximum (this only makes the risk smaller).
   if(lots > maxLot)
      lots = maxLot;

   lots = NormalizeDouble(lots, LotDigits(lotStep));

   // If even the smallest allowed lot would risk too much, we skip the trade
   // rather than risk more than we planned.
   if(lots < minLot)
   {
      whyNot = StringFormat("risking %.2f%% needs %.4f lots, but the broker's minimum is %s lots (that would risk too much)",
                            RiskPercent, idealLots, LotsToString(minLot));
      return 0.0;
   }

   moneyAtRisk = lossOneLot * lots;
   return lots;
}

//+------------------------------------------------------------------+
//| Copies the latest CLOSED-candle values of an indicator.          |
//| count = how many candles to copy, starting from the last closed  |
//| one. Returns false if the data isn't ready yet.                  |
//+------------------------------------------------------------------+
bool ReadIndicator(const int handle, const int count, double &values[])
{
   // Make [0] the newest value instead of the oldest.
   ArraySetAsSeries(values, true);

   // Start at position 1 = the last CLOSED candle (position 0 is the
   // candle that is still forming, and its values keep changing).
   int copied = CopyBuffer(handle, 0, 1, count, values);
   return (copied == count);
}

//+------------------------------------------------------------------+
//| THE SYMBOL LOCK                                                  |
//| A shared note kept by MT5 (a "global variable of the terminal",  |
//| you can see them with F3) that every copy of MyBot can read.     |
//| It holds 0 when the lock is free, or the time a copy took it.    |
//| GlobalVariableSetOnCondition changes it in one single step, so   |
//| two copies can never both take it.                               |
//+------------------------------------------------------------------+
string SymbolLockName()
{
   return "MyBot.lock." + _Symbol;           // one lock per symbol
}

//+------------------------------------------------------------------+
//| Takes this symbol's lock. Waits up to 5 seconds if another copy  |
//| holds it (normally that takes well under a second).              |
//| Returns false if the lock couldn't be taken.                     |
//+------------------------------------------------------------------+
bool TakeSymbolLock()
{
   string name = SymbolLockName();

   // Create the note if it doesn't exist yet. "Temp" means MT5 deletes it
   // when MT5 closes, so a lock can never be left behind after a restart.
   // (If another copy creates it at the same moment, that's fine too.)
   if(!GlobalVariableCheck(name) && !GlobalVariableTemp(name) && !GlobalVariableCheck(name))
   {
      Print("MyBot: could not create the shared lock for ", _Symbol, " (error ", GetLastError(), ").");
      return false;
   }

   for(int attempt = 0; attempt < 50; attempt++)
   {
      double now = (double)TimeLocal();

      // Free (0)? Take it by writing the current time.
      if(GlobalVariableSetOnCondition(name, now, 0.0))
         return true;

      // Held for more than 30 seconds? Then the copy holding it must have
      // stopped half-way (for example it was removed from its chart), so
      // take it over.
      double heldSince = GlobalVariableGet(name);
      if(heldSince > 0.0 && now - heldSince > 30.0 && GlobalVariableSetOnCondition(name, now, heldSince))
         return true;

      Sleep(100);                            // wait a tenth of a second, then try again
   }
   return false;
}

//+------------------------------------------------------------------+
//| Hands this symbol's lock back, so other copies can use it.       |
//+------------------------------------------------------------------+
void ReleaseSymbolLock()
{
   GlobalVariableSet(SymbolLockName(), 0.0);
}

//+------------------------------------------------------------------+
//| True if ANY trade is already open on this chart's symbol.        |
//| This includes trades you opened by hand, so the bot never        |
//| stacks a second trade on top of an existing one.                 |
//+------------------------------------------------------------------+
bool HasOpenPositionOnSymbol()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);  // also "selects" the position so we can read it
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| True when MT5 is connected to the broker, so the account details |
//| (such as demo or real) are up to date and can be trusted.        |
//| In the Strategy Tester they are always ready.                    |
//+------------------------------------------------------------------+
bool IsAccountInfoReady()
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;

   return TerminalInfoInteger(TERMINAL_CONNECTED) != 0 &&
          AccountInfoInteger(ACCOUNT_LOGIN) != 0;
}

//+------------------------------------------------------------------+
//| Applies the demo-only rule. Call it only when the account        |
//| details are ready. Returns false (and prints why) if the bot     |
//| must stop; returns true and remembers the check if it may run.   |
//+------------------------------------------------------------------+
bool CheckAccountType()
{
   if(!IsAccountAllowed())
   {
      Print("MyBot: STOPPED. This is a ", AccountTypeText(), " account and AllowLiveTrading is false. ",
            "Please use a demo account.");
      return false;
   }

   if(!IsDemoOrTester())
      Print("MyBot: WARNING! AllowLiveTrading is true and this is a ", AccountTypeText(),
            " account. The bot WILL trade real money.");

   accountChecked = true;
   return true;
}

//+------------------------------------------------------------------+
//| True if we are on a demo account or in the Strategy Tester       |
//| (where all money is pretend).                                    |
//+------------------------------------------------------------------+
bool IsDemoOrTester()
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;

   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   return (mode == ACCOUNT_TRADE_MODE_DEMO);
}

//+------------------------------------------------------------------+
//| The demo-only rule: trading is allowed on demo / tester, and on  |
//| any other account ONLY if AllowLiveTrading is true.              |
//| (Contest accounts count as "not demo" to stay on the safe side.) |
//+------------------------------------------------------------------+
bool IsAccountAllowed()
{
   return IsDemoOrTester() || AllowLiveTrading;
}

//+------------------------------------------------------------------+
//| A readable name for the account type, used in log messages.      |
//+------------------------------------------------------------------+
string AccountTypeText()
{
   if(MQLInfoInteger(MQL_TESTER))
      return "Strategy Tester";

   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(mode == ACCOUNT_TRADE_MODE_DEMO)    return "DEMO";
   if(mode == ACCOUNT_TRADE_MODE_CONTEST) return "CONTEST";
   return "REAL-MONEY";
}

//+------------------------------------------------------------------+
//| Writes down, in plain words, WHY a signal is a trade.            |
//|   why       = the main reason in a few words. It goes at the end |
//|               of the OPENED message, so also to your phone.      |
//|   whyDetail = the same reason with the actual numbers, for the   |
//|               Experts log.                                       |
//| Only the filters that are switched on are mentioned. A filter    |
//| that is off had no say in the decision.                          |
//+------------------------------------------------------------------+
void DescribeSignal(const ENUM_ORDER_TYPE orderType, const double &fastEma[], const double &slowEma[],
                    const double &trendEma[], const double &adx[], const datetime candleEnd,
                    string &why, string &whyDetail)
{
   bool   isBuy     = (orderType == ORDER_TYPE_BUY);
   string direction = isBuy ? "above" : "below";
   string wasSide   = isBuy ? "at or below" : "at or above";

   // EnumToString gives names like "PERIOD_H1". Cutting off the first 7
   // letters ("PERIOD_") leaves just "H1", which is shorter to read.
   string timeframe = StringSubstr(EnumToString(_Period), 7);

   // 1. The main reason: the fast line crossed the slow line.
   //    In these arrays [0] = the candle that just closed, [1] = the one before.
   why = StringFormat("%d EMA crossed %s %d EMA on %s", FastEMAPeriod, direction, SlowEMAPeriod, timeframe);
   whyDetail = StringFormat("MyBot: WHY %s on %s - on the %s candle that closed at %s server time, " +
                            "the %d EMA (%s) moved %s the %d EMA (%s). One candle earlier it was %s it (%s vs %s).",
                            SideText(orderType), _Symbol, timeframe, TimeToString(candleEnd, TIME_DATE | TIME_MINUTES),
                            FastEMAPeriod, DoubleToString(fastEma[0], _Digits), direction,
                            SlowEMAPeriod, DoubleToString(slowEma[0], _Digits),
                            wasSide, DoubleToString(fastEma[1], _Digits), DoubleToString(slowEma[1], _Digits));

   // 2. The trend filter, if it is on (then its value was read, so the array isn't empty).
   if(ArraySize(trendEma) > 0)
   {
      double lastClose = iClose(_Symbol, _Period, 1);   // the candle that just closed
      why += StringFormat(", price %s %d EMA (%s)", direction, TrendEMAPeriod, isBuy ? "uptrend" : "downtrend");
      whyDetail += StringFormat(" The candle closed at %s, %s the %d EMA (%s), so the long-term trend is %s.",
                                DoubleToString(lastClose, _Digits), direction, TrendEMAPeriod,
                                DoubleToString(trendEma[0], _Digits), isBuy ? "up" : "down");
   }

   // 3. The trend strength filter, if it is on.
   if(ArraySize(adx) > 0)
   {
      why += StringFormat(", ADX %.1f (strong trend)", adx[0]);
      whyDetail += StringFormat(" ADX is %.1f, not below the minimum of %.1f, so the trend is strong enough.",
                                adx[0], ADXMinimum);
   }
}

//+------------------------------------------------------------------+
//| "BUY" or "SELL", for log messages.                               |
//+------------------------------------------------------------------+
string SideText(const ENUM_ORDER_TYPE orderType)
{
   return (orderType == ORDER_TYPE_BUY) ? "BUY" : "SELL";
}

//+------------------------------------------------------------------+
//| Reports the standard "signal skipped" message.                   |
//+------------------------------------------------------------------+
void PrintSkip(const string side, const string reason)
{
   Report("MyBot: SKIPPED " + side + " signal on " + _Symbol + " - " + reason + ".");
}

//+------------------------------------------------------------------+
//| Prints a message in the Experts log and, if switched on, also    |
//| sends it as a push notification to your phone.                   |
//+------------------------------------------------------------------+
void Report(const string message)
{
   Print(message);

   if(!EnablePushNotifications)
      return;                               // notifications switched off in the inputs

   if(MQLInfoInteger(MQL_TESTER))
      return;                               // backtests never send notifications

   // MT5 only allows 255 characters per notification, so cut off anything longer.
   string text = StringSubstr(message, 0, 255);

   // MT5 also only allows about 2 notifications per second (and 10 per
   // minute). When several copies of MyBot run at once, a few of them can
   // try to send at the very same moment, for example when a new hourly
   // candle starts on all the charts together. If MT5 says "too often",
   // wait a second and try again (up to 3 tries) instead of losing it.
   for(int attempt = 1; attempt <= 3; attempt++)
   {
      ResetLastError();
      if(SendNotification(text))
         return;                            // sent

      int error = GetLastError();
      if(error != ERR_NOTIFICATION_TOO_FREQUENT)
      {
         Print("MyBot: could not send the phone notification (error ", error,
               "). Check Tools > Options > Notifications.");
         return;
      }
      if(attempt == 3)
      {
         Print("MyBot: MT5 says phone notifications are being sent too often, so this one ",
               "was not sent. The message above is still here in the log.");
         return;
      }
      Sleep(1000);                          // wait 1 second before trying again
   }
}

//+------------------------------------------------------------------+
//| Rounds a price to the nearest price step the broker accepts.     |
//+------------------------------------------------------------------+
double RoundToTick(const double price)
{
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0)
      return NormalizeDouble(price, _Digits);
   return NormalizeDouble(MathRound(price / tickSize) * tickSize, _Digits);
}

//+------------------------------------------------------------------+
//| How many decimal places the lot step has (0.01 -> 2, 0.1 -> 1).  |
//+------------------------------------------------------------------+
int LotDigits(const double lotStep)
{
   int    digits = 0;
   double step   = lotStep;
   while(digits < 8 && MathAbs(step - MathRound(step)) > 0.000000001)
   {
      step *= 10.0;
      digits++;
   }
   return digits;
}

//+------------------------------------------------------------------+
//| Formats a lot size with the right number of decimal places.      |
//+------------------------------------------------------------------+
string LotsToString(const double lots)
{
   return DoubleToString(lots, LotDigits(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP)));
}
//+------------------------------------------------------------------+
