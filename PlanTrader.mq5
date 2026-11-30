//+------------------------------------------------------------------+
//|                                                   PlanTrader.mq5 |
//|     Carries out ONE trade plan that you type into its inputs.    |
//|                            DEMO only.                            |
//+------------------------------------------------------------------+
//
// WHAT THIS BOT DOES
// ------------------
// YOU decide the trade (buy or sell, entry, stop loss, three targets) and
// type it into the inputs. The bot then carries the plan out, step by step:
//
// 1. WAIT. It does nothing until the price touches TriggerPrice: the Bid
//    price for a buy, the Ask price for a sell. (Bid = the price you can
//    sell at, Ask = the price you can buy at. The Ask is a little higher;
//    the gap between them is the "spread".)
// 2. ORDER. Then it places a LIMIT order at LimitPrice, with the stop loss
//    attached. A limit order waits until the price comes to LimitPrice or
//    better. If the price is ALREADY at LimitPrice or better, it buys or
//    sells straight away instead.
// 3. SIZE. The size is worked out so that hitting the stop loss loses
//    RiskPercent of your balance (1% by default), rounded down.
// 4. SPLIT. The trade is split into three positions, one for each target
//    (40% / 35% / 25% by default). Each one has its own take profit, sent
//    with its order. If the trade is too small to split (each part must be
//    at least the broker's smallest lot), it uses ONE position instead, with
//    its take profit at TP2.
// 5. BREAK-EVEN. Once target 1 is reached, the stop loss on the positions
//    still open moves to the entry price. Then the most the rest of the
//    trade can lose is a little "slippage" (the stop filling a fraction
//    away from its price) plus costs such as swap.
// 6. CANCEL. The plan is cancelled if the price doesn't touch TriggerPrice
//    within PlanExpiryHours, or if the price reaches the stop loss before
//    the order fills.
// 7. CHECK FIRST. Before it starts, it checks that the prices make sense
//    (for a buy: stop below the entry, targets above it and in order; the
//    opposite for a sell). If they don't, it refuses to start and says why.
// 8. REPORT. Every step (waiting, triggered, order placed, filled, stop
//    moved, cancelled, finished) goes to the Experts log and, if switched
//    on, to your phone. So does every position that closes (a target hit,
//    the stop loss, the break-even stop, or closed by hand): one "CLOSED"
//    message each, with its result and why it closed, from TradeSafety.mqh.
//
// When the plan is over (finished or cancelled) the bot takes itself off
// the chart, so the same plan can never run twice by accident. For a new
// plan, attach it again and type in the new numbers.
//
// The safety rules come from TradeSafety.mqh (see CLAUDE.md): demo only,
// risk sizing, one trade per symbol, the 3% daily loss limit for the whole
// account, and the messages. The three positions are ONE trade cut into
// three pieces: together they risk RiskPercent, they share one entry and
// one stop loss, and nothing is ever added to them.
//
// It needs a "hedging" account: one that can hold several positions on
// the same symbol (Exness demo accounts are hedging accounts).
//+------------------------------------------------------------------+
#property copyright   "MyBot"
#property version     "1.01"
#property description "Carries out ONE trade plan typed into its inputs: waits for the trigger, places a limit order with its stop loss,"
#property description "splits the trade over three targets and moves the stop to break-even after target 1. DEMO only unless AllowLiveTrading = true."

//==================================================================
// YOUR TRADE PLAN
// These come before the #include line below, so they are the first
// thing you see in the bot's settings window.
//==================================================================

// Buy or sell. (An "enum" is a short list of named choices. MT5 shows it
// as a drop-down list in the bot's settings.)
enum PLAN_DIRECTION
{
   PLAN_BUY  = 0,   // Buy
   PLAN_SELL = 1    // Sell
};

input group "Your trade plan (fill in every price)"
input PLAN_DIRECTION Direction               = PLAN_BUY; // Buy or sell
input double         TriggerPrice            = 0.0;   // Do nothing until price touches this (buy: the Bid, sell: the Ask)
input double         LimitPrice              = 0.0;   // Then place the order at this entry price
input double         StopLoss                = 0.0;   // Stop loss price (buy: below the entry, sell: above it)
input double         TP1Price                = 0.0;   // Target 1, the nearest
input double         TP2Price                = 0.0;   // Target 2
input double         TP3Price                = 0.0;   // Target 3, the furthest
input double         TP1Percent              = 40.0;  // % of the trade closed at target 1
input double         TP2Percent              = 35.0;  // % of the trade closed at target 2
input double         TP3Percent              = 25.0;  // % of the trade closed at target 3
input bool           MoveToBreakevenAfterTP1 = true;  // After target 1, move the stop on the rest to the entry price
input double         PlanExpiryHours         = 24.0;  // Cancel if the trigger isn't touched within this many hours (0 = never)

// The shared safety code: AllowLiveTrading, RiskPercent (default 1.0),
// the daily loss limit, notifications, and the helpers used below.
#include "TradeSafety.mqh"

input group "Other"
input ulong  MagicNumber = 20261203; // ID number stamped on this bot's orders and trades

#define BOT_NAME "PlanTrader"

//==================================================================
// THE PLAN'S PROGRESS
//==================================================================

// The plan moves through these stages, one after the other.
enum PLAN_STAGE
{
   STAGE_NEW      = 0,   // just attached: starts watching on the first price
   STAGE_WAITING  = 1,   // waiting for the price to touch TriggerPrice
   STAGE_ORDERING = 2,   // triggered: placing the order (tried again if the market is closed)
   STAGE_ACTIVE   = 3,   // order placed: waiting for it to fill, then looking after the positions
   STAGE_FINISHED = 4    // the plan is over (finished or cancelled): nothing more to do
};

// The trade is split into up to three PARTS, one for each target.
// Each part is one order, and becomes one position when the order fills.
enum PART_STATE
{
   PART_UNUSED  = 0,     // not used (its % is 0, or the trade was too small to split)
   PART_PENDING = 1,     // its limit order is waiting to fill
   PART_OPEN    = 2,     // its position is open
   PART_DONE    = 3      // its position has closed, or its order was cancelled
};

// A "struct" groups a few values that belong together.
struct PlanPart
{
   ulong      ticket;    // the order's ticket number. MT5 gives the position it opens the same ID
                         // number, so this one number follows the part from waiting order, to open
                         // position, to the history of closed trades.
   double     lots;      // the part's size
   PART_STATE state;     // where it is now
};

PlanPart   planParts[3];          // [0] = the TP1 part, [1] = the TP2 part, [2] = the TP3 part
PLAN_STAGE planStage;
bool       planIsBuy;
string     planSide;              // "BUY" or "SELL", for messages
double     planTrigger;           // the plan's prices, rounded to a price the broker accepts
double     planEntry;
double     planStop;
double     planTarget[3];
bool       planSplit;             // true = up to three parts; false = ONE position closed at TP2
int        planTriggerSide;       // where the watched price started: -1 below the trigger, +1 above it, 0 on it
bool       planTp1Reached;        // true once target 1 has been reached
bool       planBreakevenDone;     // true once the stop has been moved to the entry price
bool       planWarnedTooClose;    // true once we said the stop can't be moved yet (said only once)
bool       planWarnedClosed;      // true once we said the market is closed (said only once)
datetime   planStart;             // when the bot started waiting for the trigger (server time)
datetime   planRetryAt;           // after "market closed" or a failed change, don't try again before this time
datetime   planLimitCheckAt;      // while an order waits, the daily loss limit is checked every 5 seconds
uint       planId;                // a number made from the plan's prices, to recognise the same plan after a restart
string     planSaveName;          // start of the names under which the plan's progress is saved

//+------------------------------------------------------------------+
//| OnInit runs ONCE when the bot starts.                            |
//+------------------------------------------------------------------+
int OnInit()
{
   // MT5 keeps the bot's variables when only the inputs or the chart's
   // timeframe change, so everything is set again here, on purpose.
   ResetState();

   int safety = SafetyInit(BOT_NAME, MagicNumber);
   if(safety != INIT_SUCCEEDED)
      return safety;

   string problem = "";
   if(!PlanMakesSense(problem))
   {
      Report(StringFormat("%s: REFUSED to start on %s - %s. Nothing was traded. Fix the inputs and attach the bot again.",
                          BOT_NAME, _Symbol, problem));
      return INIT_PARAMETERS_INCORRECT;
   }

   // The plan's progress is saved in MT5's "global variables" (press F3 to
   // see them), so after a restart the bot carries on where it left off
   // instead of starting the plan again.
   planSaveName = BOT_NAME + "." + _Symbol + "." + IntegerToString((long)MagicNumber) + ".";
   planId       = PlanFingerprint();
   if(!RestoreOrStartPlan())
      return INIT_FAILED;

   // Report this bot's positions on this symbol when they close (see TradeSafety.mqh).
   CloseReportWatch(_Symbol);

   // A timer as well as price ticks, so the time limit is still checked
   // when no prices arrive.
   EventSetTimer(10);

   PrintFormat("%s: started on %s. Account: %s. %s plan, risk %.2f%% of the balance, daily loss limit %s.",
               BOT_NAME, _Symbol, safetyAccountChecked ? AccountTypeText() : "not checked yet (waiting for connection)",
               planSide, RiskPercent,
               DailyLossLimitPercent > 0.0 ? DoubleToString(DailyLossLimitPercent, 2) + "%" : "off");

   // Report any of this plan's positions that closed while the bot was off.
   ReportClosedTrades();
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| OnDeinit runs ONCE when the bot stops.                           |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();

   // The plan only stops when YOU take the bot off the chart (or close the
   // chart). After a restart, a timeframe change or a new compile it carries
   // on, because its progress is saved. (In the Strategy Tester the test has
   // simply ended, so there is nothing to tidy up.)
   if(MQLInfoInteger(MQL_TESTER) || (reason != REASON_REMOVE && reason != REASON_CHARTCLOSE))
      return;
   if(planStage == STAGE_FINISHED || planStage == STAGE_NEW)
      return;                               // already reported and tidied up, or never started

   int deleted = CancelPendingParts();
   if(AnyPart(PART_OPEN))
   {
      SavePlan();                           // so attaching the same plan again carries on with these positions
      Report(StringFormat("%s: REMOVED from the chart. The open position(s) on %s keep their stop loss and take profit, "
                          "but the stop will no longer be moved to break-even.%s Attach PlanTrader again with the same plan "
                          "to carry on looking after them.",
                          BOT_NAME, _Symbol, deleted > 0 ? " The parts still waiting to fill were deleted." : ""));
   }
   else
   {
      DeleteOwnOrders();
      DeleteSavedPlan();
      Report(StringFormat("%s: REMOVED from the chart, so the plan on %s is cancelled%s.",
                          BOT_NAME, _Symbol, deleted > 0 ? " and its waiting order deleted" : ""));
   }
}

void OnTick()  { Process(); }
void OnTimer() { Process(); }

//+------------------------------------------------------------------+
//| Runs every time something happens to a trade or order on the     |
//| account. Used to report this bot's positions closing.            |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   ReportClosedTrades();
}

//+------------------------------------------------------------------+
//| Runs on every price tick and every 10 seconds.                   |
//| Each stage hands over to the next one straight away, so a single |
//| tick can trigger the plan AND place the order.                   |
//+------------------------------------------------------------------+
void Process()
{
   if(planStage == STAGE_FINISHED)
      return;
   if(!SafetyAccountReady())
      return;                               // not connected yet, or not allowed to trade
   ReportClosedTradesOncePerMinute();       // safety net in case a close was missed while MT5 was offline

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick) || tick.bid <= 0.0 || tick.ask <= 0.0)
      return;                               // no price yet

   if(planStage == STAGE_NEW)      StartWatching(tick);
   if(planStage == STAGE_WAITING)  WatchTrigger(tick);
   if(planStage == STAGE_ORDERING) TryPlaceOrders(tick);
   if(planStage == STAGE_ACTIVE)   LookAfterTrade(tick);
}

//==================================================================
// STEP 1: START WATCHING, THEN WAIT FOR THE TRIGGER
//==================================================================

//+------------------------------------------------------------------+
//| The first price after the bot starts: the plan begins.           |
//+------------------------------------------------------------------+
void StartWatching(const MqlTick &tick)
{
   // Three positions on one symbol need a "hedging" account. A "netting"
   // account would merge them into one, and the plan couldn't work.
   if((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   {
      EndPlan("REFUSED to start on " + _Symbol + " - this account is a 'netting' account, which keeps only one position "
              "per symbol. PlanTrader needs a 'hedging' account for its three positions. Nothing was traded.");
      return;
   }

   planStart = TimeTradeServer();
   double now = WatchedPrice(tick);
   // Remember which side of the trigger the price starts on. "Touching"
   // the trigger means the price reaches it from that side.
   planTriggerSide = (now < planTrigger) ? -1 : ((now > planTrigger) ? 1 : 0);
   planStage = STAGE_WAITING;
   SavePlan();

   string timeLimit = (PlanExpiryHours > 0.0)
                      ? "Cancelled if not triggered by " + TimeToString(ExpiryTime(), TIME_DATE | TIME_MINUTES) + " (server time)."
                      : "No time limit.";
   Report(StringFormat("%s: WAITING on %s - %s plan. Waiting for the %s (now %s) to touch %s. Then: %s LIMIT at %s, "
                       "stop loss %s, targets %s / %s / %s (%g%% / %g%% / %g%%). %s",
                       BOT_NAME, _Symbol, planSide, WatchedName(), Px(now), Px(planTrigger), planSide, Px(planEntry),
                       Px(planStop), Px(planTarget[0]), Px(planTarget[1]), Px(planTarget[2]),
                       TP1Percent, TP2Percent, TP3Percent, timeLimit));
}

//+------------------------------------------------------------------+
//| Waits for the Bid (buy) or Ask (sell) to touch TriggerPrice.     |
//+------------------------------------------------------------------+
void WatchTrigger(const MqlTick &tick)
{
   double now     = WatchedPrice(tick);
   bool   touched = (planTriggerSide == 0) ||
                    (planTriggerSide < 0 && now >= planTrigger) ||   // came UP to the trigger
                    (planTriggerSide > 0 && now <= planTrigger);     // came DOWN to the trigger
   if(!touched)
   {
      if(PlanExpiryHours > 0.0 && TimeTradeServer() >= ExpiryTime())
         EndPlan(StringFormat("CANCELLED on %s - the %s did not touch the trigger %s within %g hours. Nothing was traded.",
                              _Symbol, WatchedName(), Px(planTrigger), PlanExpiryHours));
      return;
   }

   planStage = STAGE_ORDERING;
   SavePlan();
   Report(StringFormat("%s: TRIGGERED on %s - the %s touched %s (now %s). Placing the %s order at %s.",
                       BOT_NAME, _Symbol, WatchedName(), Px(planTrigger), Px(now), planSide, Px(planEntry)));
}

//==================================================================
// STEP 2: PLACE THE ORDER
//==================================================================

//+------------------------------------------------------------------+
//| Runs the safety checks, then places the order.                   |
//| If anything stops the trade, the plan is cancelled and the       |
//| reason reported. "Market closed" is the one exception: then it   |
//| tries again every RetrySeconds.                                  |
//+------------------------------------------------------------------+
void TryPlaceOrders(const MqlTick &tick)
{
   if(StopReached(tick))
   {
      EndPlan("CANCELLED on " + _Symbol + " - the price reached the stop loss " + Px(planStop) +
              " before the order could be placed. Nothing was traded.");
      return;
   }
   if(TimeTradeServer() < planRetryAt)
      return;                               // waiting to try again (the market was closed)

   // The same safety checks as every other bot (see TradeSafety.mqh).
   if(!IsAccountAllowed())
   {
      SkipPlan("this is a " + AccountTypeText() + " account and AllowLiveTrading is false");
      return;
   }
   if(!AlgoTradingAllowed())
   {
      SkipPlan("Algo Trading is switched off (the 'Algo Trading' button in the toolbar, or 'Allow Algo Trading' in the bot's settings)");
      return;
   }
   string limitReason = "";
   if(DailyLossLimitReached(limitReason))
   {
      SkipPlan(limitReason);
      return;
   }
   // The shared lock stops another bot opening a trade on this symbol at the same moment.
   if(!TakeSymbolLock(_Symbol))
   {
      SkipPlan("another bot is opening a trade on " + _Symbol + " right now");
      return;
   }
   PlaceOrdersWhileLocked(tick);
   ReleaseSymbolLock(_Symbol);
}

//+------------------------------------------------------------------+
//| The rest of TryPlaceOrders. Only called while holding the lock.  |
//+------------------------------------------------------------------+
void PlaceOrdersWhileLocked(const MqlTick &tick)
{
   // One trade at a time per symbol: no open trade AND no waiting order on
   // this symbol, from anyone (another bot, or you by hand).
   if(HasOpenPositionOnSymbol(_Symbol))
   {
      SkipPlan("a trade is already open on " + _Symbol + " (one trade per symbol)");
      return;
   }
   if(HasPendingOrderOnSymbol(_Symbol))
   {
      SkipPlan("an order is already waiting on " + _Symbol + " (one trade per symbol)");
      return;
   }

   // Size: hitting the stop loss from LimitPrice loses RiskPercent, rounded
   // down. If the order fills straight away at a BETTER price than
   // LimitPrice, the stop is closer, so the loss would be smaller, never bigger.
   ENUM_ORDER_TYPE dealType    = planIsBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double          moneyAtRisk = 0.0;
   string          whyNot      = "";
   double          totalLots   = CalculateLotSize(_Symbol, dealType, planEntry, planStop, moneyAtRisk, whyNot);
   if(totalLots <= 0.0)
   {
      SkipPlan(whyNot);
      return;
   }

   // "Margin" is the deposit the broker holds while a trade is open.
   double marginNeeded = 0.0;
   if(!OrderCalcMargin(dealType, _Symbol, totalLots, planEntry, marginNeeded))
   {
      SkipPlan("could not work out the margin needed (error " + IntegerToString(GetLastError()) + ")");
      return;
   }
   if(marginNeeded > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      SkipPlan("not enough free margin for " + LotsToString(_Symbol, totalLots) + " lots");
      return;
   }

   SplitIntoParts(totalLots);

   // Is the price already at LimitPrice or better? A buy limit can only
   // wait BELOW the Ask, and a sell limit ABOVE the Bid. If the price is
   // already there, the bot buys or sells now, at that price or better.
   bool fillNow = planIsBuy ? (tick.ask <= planEntry) : (tick.bid >= planEntry);

   int    placed = 0;
   string problems = "";
   double openPrice[3] = {0.0, 0.0, 0.0};
   for(int k = 0; k < 3; k++)
   {
      if(planParts[k].lots <= 0.0)
         continue;
      uint result = 0;
      if(SendPart(k, fillNow, tick, openPrice[k], result))
      {
         placed++;
         continue;
      }
      // The market is closed: nothing was sent, so try the whole thing again later.
      if(result == TRADE_RETCODE_MARKET_CLOSED && placed == 0)
      {
         for(int j = 0; j < 3; j++)
         {
            planParts[j].state  = PART_UNUSED;
            planParts[j].ticket = 0;
         }
         planRetryAt = TimeTradeServer() + RetrySeconds;
         if(!planWarnedClosed)
            Report(StringFormat("%s: WAITING on %s - the plan is triggered, but the broker says the market is closed. "
                                "Trying again every %d seconds (cancelled if the price reaches the stop loss first).",
                                BOT_NAME, _Symbol, RetrySeconds));
         planWarnedClosed = true;
         return;
      }
      problems += (problems == "" ? "" : "; ") + PartName(k) + ": " + safetyTrade.ResultRetcodeDescription() +
                  " (code " + IntegerToString((int)result) + ")";
      planParts[k].lots  = 0.0;
      planParts[k].state = PART_UNUSED;
   }

   if(placed == 0)
   {
      SkipPlan("the broker rejected the order: " + problems);
      return;
   }
   planStage = STAGE_ACTIVE;
   SavePlan();

   // How much the parts that were placed would lose if the stop is hit.
   double risk = 0.0, lots = 0.0, firstPrice = 0.0;
   for(int k = 0; k < 3; k++)
   {
      if(planParts[k].state == PART_UNUSED)
         continue;
      double price  = fillNow ? openPrice[k] : planEntry;
      double profit = 0.0;
      if(OrderCalcProfit(dealType, _Symbol, planParts[k].lots, price, planStop, profit))
         risk += MathAbs(profit);
      lots += planParts[k].lots;
      if(firstPrice <= 0.0)
         firstPrice = price;
   }
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   string riskText = StringFormat("If the stop loss is hit, the loss is about %.2f %s (%.2f%% of the balance).",
                                  risk, AccountInfoString(ACCOUNT_CURRENCY), balance > 0.0 ? risk / balance * 100.0 : 0.0);
   if(fillNow)
      Report(StringFormat("%s: FILLED STRAIGHT AWAY on %s - the %s was already at %s or better, so it %s %s lots now at %s: %s. Stop loss %s. %s",
                          BOT_NAME, _Symbol, planIsBuy ? "Ask" : "Bid", Px(planEntry), planIsBuy ? "BOUGHT" : "SOLD",
                          LotsToString(_Symbol, lots), Px(firstPrice), PartsText(), Px(planStop), riskText));
   else
      Report(StringFormat("%s: ORDER PLACED on %s - %s LIMIT at %s with stop loss %s: %s. %s",
                          BOT_NAME, _Symbol, planSide, Px(planEntry), Px(planStop), PartsText(), riskText));
   if(problems != "")
      Report(BOT_NAME + ": PROBLEM on " + _Symbol + " - some parts could not be placed: " + problems + ".");
}

//+------------------------------------------------------------------+
//| Sends the order for one part, with its stop loss AND its take    |
//| profit attached. fillNow = buy/sell straight away; otherwise a   |
//| limit order that waits at LimitPrice.                            |
//+------------------------------------------------------------------+
bool SendPart(const int k, const bool fillNow, const MqlTick &tick, double &openPrice, uint &result)
{
   string comment = BOT_NAME + " TP" + IntegerToString(k + 1);
   bool   sent    = false;

   // Brokers accept different "filling" rules (how an order may be filled).
   // First the one MT5 says this symbol accepts; if the broker still says no,
   // one more try with the other common rule.
   for(int attempt = 0; attempt < 2; attempt++)
   {
      if(attempt == 0)
         safetyTrade.SetTypeFillingBySymbol(_Symbol);
      else
         safetyTrade.SetTypeFilling(ORDER_FILLING_RETURN);

      if(fillNow)
         sent = planIsBuy ? safetyTrade.Buy(planParts[k].lots, _Symbol, tick.ask, planStop, planTarget[k], comment)
                          : safetyTrade.Sell(planParts[k].lots, _Symbol, tick.bid, planStop, planTarget[k], comment);
      else
         sent = planIsBuy ? safetyTrade.BuyLimit(planParts[k].lots, planEntry, _Symbol, planStop, planTarget[k], ORDER_TIME_GTC, 0, comment)
                          : safetyTrade.SellLimit(planParts[k].lots, planEntry, _Symbol, planStop, planTarget[k], ORDER_TIME_GTC, 0, comment);
      result = safetyTrade.ResultRetcode();
      if(result != TRADE_RETCODE_INVALID_FILL)
         break;
   }

   bool worked = sent && (result == TRADE_RETCODE_DONE || result == TRADE_RETCODE_DONE_PARTIAL ||
                          result == TRADE_RETCODE_PLACED);
   if(!worked)
      return false;

   planParts[k].ticket = safetyTrade.ResultOrder();
   planParts[k].state  = fillNow ? PART_OPEN : PART_PENDING;
   openPrice = safetyTrade.ResultPrice();
   if(openPrice <= 0.0)
      openPrice = fillNow ? (planIsBuy ? tick.ask : tick.bid) : planEntry;
   return true;
}

//+------------------------------------------------------------------+
//| Splits the total size over the three targets.                    |
//| Every part must be a size the broker accepts: a whole number of  |
//| "lot steps" (0.01 lots on most symbols) and at least the         |
//| smallest lot. If that's impossible, ONE position closes at TP2.  |
//+------------------------------------------------------------------+
void SplitIntoParts(const double totalLots)
{
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double share[3];
   share[0] = TP1Percent;
   share[1] = TP2Percent;
   share[2] = TP3Percent;

   // Count in lot steps. Round each part DOWN first...
   long   totalSteps = (long)MathFloor(totalLots / step + 0.0000001);
   long   steps[3];
   double leftOver[3];
   long   given = 0;
   for(int k = 0; k < 3; k++)
   {
      double exact = (double)totalSteps * share[k] / 100.0;
      steps[k]     = (long)MathFloor(exact + 0.0000001);
      leftOver[k]  = exact - (double)steps[k];
      given       += steps[k];
   }
   // ...then hand the few steps left over, one at a time, to the parts that
   // lost the most in the rounding. The total stays the same rounded-down size,
   // and the split stays as close as possible to your percentages.
   for(long spare = totalSteps - given; spare > 0; spare--)
   {
      int best = -1;
      for(int k = 0; k < 3; k++)
         if(share[k] > 0.0 && (best < 0 || leftOver[k] > leftOver[best]))
            best = k;
      if(best < 0)
         break;
      steps[best]++;
      leftOver[best] = -1.0;                // each part gets at most one spare step
   }

   // Can every part that has a share be at least the smallest lot?
   planSplit = true;
   for(int k = 0; k < 3; k++)
      if(share[k] > 0.0 && (double)steps[k] * step < minLot - 0.0000001)
         planSplit = false;

   int lotDigits = LotDigits(step);
   for(int k = 0; k < 3; k++)
   {
      planParts[k].ticket = 0;
      planParts[k].state  = PART_UNUSED;
      planParts[k].lots   = planSplit ? NormalizeDouble((double)steps[k] * step, lotDigits) : 0.0;
   }
   if(!planSplit)
      planParts[1].lots = totalLots;        // too small to split: ONE position, closed at TP2
}

//==================================================================
// STEPS 3 TO 6: LOOK AFTER THE ORDER AND THE TRADE
//==================================================================

//+------------------------------------------------------------------+
//| Runs on every tick once the order is placed:                     |
//|  1. reports fills and closed positions,                          |
//|  2. notices when target 1 is reached,                            |
//|  3. moves the stop to break-even,                                |
//|  4. cancels a waiting order if the plan says so,                 |
//|  5. ends the plan when everything is closed.                     |
//+------------------------------------------------------------------+
void LookAfterTrade(const MqlTick &tick)
{
   bool   changed     = false;
   bool   targetHit   = false;
   bool   partClosed  = false;
   string filledText  = "", deletedText = "";
   double filledLots  = 0.0, filledPrice = 0.0;

   // --- 1. What happened to each part since the last tick? -------------
   for(int k = 0; k < 3; k++)
   {
      if(planParts[k].state != PART_PENDING && planParts[k].state != PART_OPEN)
         continue;
      bool       everFilled = false;
      PART_STATE nowState   = CheckPart(k, everFilled);
      if(nowState == planParts[k].state)
         continue;
      changed = true;

      if(planParts[k].state == PART_PENDING && everFilled)
      {
         filledLots += planParts[k].lots;
         filledPrice = PartOpenPrice(k);
         filledText += (filledText == "" ? "" : ", ") + LotsToString(_Symbol, planParts[k].lots) + " lots for " + PartName(k);
      }
      if(nowState == PART_DONE)
      {
         if(everFilled)
         {
            // The position has closed. Its "CLOSED" message (entry, close,
            // result, why) comes from the closed-trade report in TradeSafety.mqh.
            partClosed = true;
            if(ClosedAtTarget(k))
               targetHit = true;
         }
         else
            deletedText += (deletedText == "" ? "" : " | ") + PartName(k) + ": its order was deleted before it filled (not by PlanTrader)";
      }
      planParts[k].state = nowState;
   }
   if(filledText != "")
      Report(StringFormat("%s: FILLED on %s - %s %s lots at %s (%s). Stop loss %s.",
                          BOT_NAME, _Symbol, planSide, LotsToString(_Symbol, filledLots), Px(filledPrice), filledText, Px(planStop)));
   if(partClosed)
      ReportClosedTrades();                 // the CLOSED message(s) now, before the messages below
   if(deletedText != "")
      Report(BOT_NAME + ": " + _Symbol + " - " + deletedText + ".");

   // --- 2. Has target 1 been reached? ----------------------------------
   // Any target being hit means target 1 was reached (it is the nearest).
   // When there is no TP1 position (the trade was too small to split, or
   // TP1Percent is 0), the price itself tells us.
   if(!planTp1Reached && (targetHit || (AnyPart(PART_OPEN) && PriceReached(tick, planTarget[0]))))
   {
      planTp1Reached = true;
      changed = true;
      if(planParts[0].state == PART_UNUSED)
         Report(StringFormat("%s: TARGET 1 REACHED on %s (%s) - no position closes here, because %s.",
                             BOT_NAME, _Symbol, Px(planTarget[0]),
                             planSplit ? "TP1Percent is 0" : "the trade was too small to split and its one position closes at TP2"));
   }

   // --- 3. Move the stop to break-even once target 1 is reached --------
   if(planTp1Reached && MoveToBreakevenAfterTP1 && !planBreakevenDone && AnyPart(PART_OPEN) &&
      TimeTradeServer() >= planRetryAt)
   {
      if(MoveStopsToEntry(tick))
         changed = true;
   }

   // --- 4. An order still waiting? Cancel it if the plan says so -------
   if(AnyPart(PART_PENDING))
   {
      string why = "";
      if(StopReached(tick))
         why = "the price reached the stop loss " + Px(planStop) + " before the order filled";
      else if(OtherTradeOnSymbol())
         why = "another trade was opened on " + _Symbol + " while the order was waiting (one trade per symbol)";
      else if(TimeTradeServer() >= planLimitCheckAt)
      {
         planLimitCheckAt = TimeTradeServer() + 5;
         string limitReason = "";
         if(DailyLossLimitReached(limitReason))
            why = limitReason;              // a fill now would be a NEW trade, which the limit forbids
      }
      if(why != "")
      {
         CancelPendingParts();
         changed = true;
         if(!PlanHasTraded())
         {
            EndPlan("CANCELLED on " + _Symbol + " - " + why + ". The order was deleted; nothing was traded.");
            return;
         }
         Report(BOT_NAME + ": CANCELLED the parts still waiting on " + _Symbol + " - " + why +
                ". The positions already open keep their stop loss and targets.");
      }
   }

   // --- 5. Everything closed? Then the plan is over --------------------
   if(!AnyPart(PART_PENDING) && !AnyPart(PART_OPEN))
   {
      if(!PlanHasTraded())
      {
         EndPlan("CANCELLED on " + _Symbol + " - the order was deleted before it filled (not by PlanTrader). Nothing was traded.");
         return;
      }
      double result  = PlanResult();
      double before  = AccountInfoDouble(ACCOUNT_BALANCE) - result;
      EndPlan(StringFormat("FINISHED on %s - every position of the plan is closed. Result of the whole plan: %s (%+.2f%% of the balance).",
                           _Symbol, MoneyText(result), before > 0.0 ? result / before * 100.0 : 0.0));
      return;
   }
   if(changed)
      SavePlan();
}

//+------------------------------------------------------------------+
//| Moves the stop loss of every open part to its entry price.       |
//| Returns true when that is done (or there was nothing to move).   |
//+------------------------------------------------------------------+
bool MoveStopsToEntry(const MqlTick &tick)
{
   // The broker wants a stop at least this far from the current price.
   double minGap     = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double closePrice = planIsBuy ? tick.bid : tick.ask;     // a buy closes at the Bid, a sell at the Ask
   double newStop    = 0.0;
   int    openParts  = 0;

   for(int k = 0; k < 3; k++)
   {
      if(planParts[k].state != PART_OPEN)
         continue;
      ulong position = FindPositionById(planParts[k].ticket);
      if(position == 0 || !PositionSelectByTicket(position))
         continue;
      openParts++;
      double openPrice  = PositionGetDouble(POSITION_PRICE_OPEN);
      double stopNow    = PositionGetDouble(POSITION_SL);
      double takeProfit = PositionGetDouble(POSITION_TP);
      double breakEven  = RoundToTick(_Symbol, openPrice);
      newStop = breakEven;

      // CLAUDE.md: a stop may only ever move in the trade's favour.
      bool inFavour = planIsBuy ? (stopNow <= 0.0 || breakEven > stopNow) : (stopNow <= 0.0 || breakEven < stopNow);
      if(!inFavour)
         continue;                          // already at the entry price (or better)

      double gap = planIsBuy ? closePrice - breakEven : breakEven - closePrice;
      if(gap <= minGap)
      {
         if(!planWarnedTooClose)
            Print(BOT_NAME, ": target 1 was reached, but the price is too close to the entry (or back past it) for the broker ",
                  "to accept a stop there yet. Will keep trying on every tick.");
         planWarnedTooClose = true;
         return false;
      }
      // Keep the take profit exactly as it is (it is never removed).
      if(!safetyTrade.PositionModify(position, breakEven, takeProfit) || safetyTrade.ResultRetcode() != TRADE_RETCODE_DONE)
      {
         Print(BOT_NAME, ": could not move the stop to break-even on ", _Symbol, " (", safetyTrade.ResultRetcodeDescription(),
               "). Will try again in ", RetrySeconds, " seconds.");
         planRetryAt = TimeTradeServer() + RetrySeconds;
         return false;
      }
   }

   planBreakevenDone = true;
   if(openParts > 0)
      Report(StringFormat("%s: STOP MOVED on %s - target 1 was reached, so the stop loss on the %d position(s) still open "
                          "moved from %s to the entry price %s (break-even). From here the most they can lose is a little slippage plus costs such as swap.",
                          BOT_NAME, _Symbol, openParts, Px(planStop), Px(newStop)));
   return true;
}

//+------------------------------------------------------------------+
//| Where is this part now? Looks at the waiting orders, the open    |
//| positions and the history, in that order. everFilled is set to   |
//| true if the part's order has filled (even if it closed since).   |
//+------------------------------------------------------------------+
PART_STATE CheckPart(const int k, bool &everFilled)
{
   ulong ticket = planParts[k].ticket;
   everFilled = false;

   if(OrderSelect(ticket))
      return PART_PENDING;                  // still waiting to fill
   if(FindPositionById(ticket) > 0)
   {
      everFilled = true;
      return PART_OPEN;
   }
   // Neither waiting nor open: it either filled and closed since, or its
   // order was cancelled. The history of deals tells which.
   if(HistorySelectByPosition(ticket) && HistoryDealsTotal() > 0)
   {
      everFilled = true;
      double closedLots = 0.0, closePrice = 0.0, money = 0.0;
      ENUM_DEAL_REASON reason = DEAL_REASON_CLIENT;
      // No closing deal yet = MT5 is still updating its lists: still open.
      return GetClosing(ticket, closedLots, closePrice, reason, money) ? PART_DONE : PART_OPEN;
   }
   if(HistoryOrderSelect(ticket))
      return PART_DONE;                     // cancelled without filling
   return planParts[k].state;               // MT5 doesn't know yet: look again on the next tick
}

//+------------------------------------------------------------------+
//| Finds a position's closing deal: size, price, why it closed      |
//| (take profit, stop loss, by hand...) and the money it made or    |
//| lost, costs included. Returns false if it hasn't closed.         |
//+------------------------------------------------------------------+
bool GetClosing(const ulong positionId, double &closedLots, double &closePrice, ENUM_DEAL_REASON &reason, double &money)
{
   closedLots = 0.0;
   closePrice = 0.0;
   money      = 0.0;
   reason     = DEAL_REASON_CLIENT;
   if(positionId == 0 || !HistorySelectByPosition(positionId))
      return false;

   bool found = false;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
         continue;
      money += HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) +
               HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
      ENUM_DEAL_ENTRY dealEntry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(dealEntry == DEAL_ENTRY_OUT || dealEntry == DEAL_ENTRY_OUT_BY)
      {
         found       = true;
         closedLots += HistoryDealGetDouble(deal, DEAL_VOLUME);
         closePrice  = HistoryDealGetDouble(deal, DEAL_PRICE);
         reason      = (ENUM_DEAL_REASON)HistoryDealGetInteger(deal, DEAL_REASON);
      }
   }
   return found;
}

//+------------------------------------------------------------------+
//| True if part k closed at its take profit (its target was hit).   |
//+------------------------------------------------------------------+
bool ClosedAtTarget(const int k)
{
   double closedLots = 0.0, closePrice = 0.0, money = 0.0;
   ENUM_DEAL_REASON reason = DEAL_REASON_CLIENT;
   return GetClosing(planParts[k].ticket, closedLots, closePrice, reason, money) && reason == DEAL_REASON_TP;
}

//+------------------------------------------------------------------+
//| Deletes the parts' orders that are still waiting to fill.        |
//| Returns how many were deleted.                                   |
//+------------------------------------------------------------------+
int CancelPendingParts()
{
   int cancelled = 0;
   for(int k = 0; k < 3; k++)
   {
      if(planParts[k].state != PART_PENDING)
         continue;
      if(OrderSelect(planParts[k].ticket) && !safetyTrade.OrderDelete(planParts[k].ticket))
         continue;                          // couldn't delete it (it may have filled this very moment): looked at again next tick
      // If part of the order had already filled, that piece stays open.
      planParts[k].state = (FindPositionById(planParts[k].ticket) > 0) ? PART_OPEN : PART_DONE;
      cancelled++;
   }
   return cancelled;
}

//==================================================================
// THE END OF THE PLAN
//==================================================================

//+------------------------------------------------------------------+
//| The plan is over: report it, tidy up, and take the bot off the   |
//| chart so the same plan can never run twice.                      |
//+------------------------------------------------------------------+
void EndPlan(const string message)
{
   ReportClosedTrades();                    // every CLOSED message goes out before this last one
   DeleteOwnOrders();                       // never leave a waiting order of this plan behind
   planStage = STAGE_FINISHED;
   DeleteSavedPlan();
   Report(BOT_NAME + ": " + message + " PlanTrader has now taken itself off the chart; attach it again for a new plan.");
   ExpertRemove();
}

//+------------------------------------------------------------------+
//| A safety check stopped the trade: say why and cancel the plan.   |
//+------------------------------------------------------------------+
void SkipPlan(const string reason)
{
   EndPlan("SKIPPED the " + planSide + " plan on " + _Symbol + " - " + reason + ". The plan is cancelled; nothing was traded.");
}

//==================================================================
// CHECKING THE PLAN BEFORE IT STARTS
//==================================================================

//+------------------------------------------------------------------+
//| Puts every variable back to its starting value.                  |
//+------------------------------------------------------------------+
void ResetState()
{
   planStage          = STAGE_NEW;
   planIsBuy          = (Direction == PLAN_BUY);
   planSide           = planIsBuy ? "BUY" : "SELL";
   planSplit          = true;
   planTriggerSide    = 0;
   planTp1Reached     = false;
   planBreakevenDone  = false;
   planWarnedTooClose = false;
   planWarnedClosed   = false;
   planStart          = 0;
   planRetryAt        = 0;
   planLimitCheckAt   = 0;
   for(int k = 0; k < 3; k++)
   {
      planParts[k].ticket = 0;
      planParts[k].lots   = 0.0;
      planParts[k].state  = PART_UNUSED;
   }
   // Prices are rounded to the symbol's price step, as the broker will see them.
   planTrigger   = RoundToTick(_Symbol, TriggerPrice);
   planEntry     = RoundToTick(_Symbol, LimitPrice);
   planStop      = RoundToTick(_Symbol, StopLoss);
   planTarget[0] = RoundToTick(_Symbol, TP1Price);
   planTarget[1] = RoundToTick(_Symbol, TP2Price);
   planTarget[2] = RoundToTick(_Symbol, TP3Price);
}

//+------------------------------------------------------------------+
//| Step 7: do the plan's numbers make sense? If not, problem says   |
//| why in plain words.                                              |
//+------------------------------------------------------------------+
bool PlanMakesSense(string &problem)
{
   if(TriggerPrice <= 0.0 || LimitPrice <= 0.0 || StopLoss <= 0.0 ||
      TP1Price <= 0.0 || TP2Price <= 0.0 || TP3Price <= 0.0)
   {
      problem = "every price must be filled in: TriggerPrice, LimitPrice, StopLoss, TP1Price, TP2Price and TP3Price";
      return false;
   }
   if(TP1Percent < 0.0 || TP2Percent < 0.0 || TP3Percent < 0.0)
   {
      problem = "TP1Percent, TP2Percent and TP3Percent can't be negative";
      return false;
   }
   double totalPercent = TP1Percent + TP2Percent + TP3Percent;
   if(MathAbs(totalPercent - 100.0) > 0.001)
   {
      problem = StringFormat("TP1Percent + TP2Percent + TP3Percent must add up to 100 (they add up to %g)", totalPercent);
      return false;
   }
   if(PlanExpiryHours < 0.0)
   {
      problem = "PlanExpiryHours can't be negative (use 0 for no time limit)";
      return false;
   }

   if(planIsBuy)
   {
      if(planStop >= planEntry)
         problem = "for a BUY the stop loss must be BELOW the entry, but StopLoss " + Px(planStop) +
                   " is not below LimitPrice " + Px(planEntry);
      else if(planStop >= planTrigger)
         problem = "for a BUY the stop loss must be BELOW TriggerPrice, otherwise touching the trigger would already mean the stop is reached";
      else if(planTarget[0] <= planEntry)
         problem = "for a BUY the targets must be ABOVE the entry, but TP1Price " + Px(planTarget[0]) +
                   " is not above LimitPrice " + Px(planEntry);
      else if(planTarget[1] <= planTarget[0] || planTarget[2] <= planTarget[1])
         problem = "for a BUY the targets must go UP in order: TP1Price < TP2Price < TP3Price";
   }
   else
   {
      if(planStop <= planEntry)
         problem = "for a SELL the stop loss must be ABOVE the entry, but StopLoss " + Px(planStop) +
                   " is not above LimitPrice " + Px(planEntry);
      else if(planStop <= planTrigger)
         problem = "for a SELL the stop loss must be ABOVE TriggerPrice, otherwise touching the trigger would already mean the stop is reached";
      else if(planTarget[0] >= planEntry)
         problem = "for a SELL the targets must be BELOW the entry, but TP1Price " + Px(planTarget[0]) +
                   " is not below LimitPrice " + Px(planEntry);
      else if(planTarget[1] >= planTarget[0] || planTarget[2] >= planTarget[1])
         problem = "for a SELL the targets must go DOWN in order: TP1Price > TP2Price > TP3Price";
   }
   return problem == "";
}

//==================================================================
// SAVING THE PLAN'S PROGRESS (so a restart carries on, not starts again)
//==================================================================

//+------------------------------------------------------------------+
//| Turns the plan's numbers into one whole number (a "fingerprint"),|
//| so a restarted bot can tell whether it has the SAME plan.        |
//| This uses "FNV-1a", a simple and well-known way to do it.        |
//+------------------------------------------------------------------+
uint PlanFingerprint()
{
   string text = StringFormat("%d|%s|%s|%s|%s|%s|%s|%.3f|%.3f|%.3f", (int)Direction, Px(planTrigger), Px(planEntry), Px(planStop),
                              Px(planTarget[0]), Px(planTarget[1]), Px(planTarget[2]), TP1Percent, TP2Percent, TP3Percent);
   uint hash = (uint)2166136261;
   for(int i = 0; i < StringLen(text); i++)
   {
      hash ^= (uint)StringGetCharacter(text, i);
      hash *= (uint)16777619;
   }
   return hash;
}

//+------------------------------------------------------------------+
//| On start: carry on with the same plan after a restart, or start  |
//| a new one. Returns false if the new plan must not start.         |
//+------------------------------------------------------------------+
bool RestoreOrStartPlan()
{
   // The same plan was running before (MT5 restarted, the timeframe changed...):
   // carry on exactly where it was.
   if(GlobalVariableCheck(planSaveName + "id") && (uint)LoadValue("id") == planId)
   {
      planStage         = (PLAN_STAGE)(int)LoadValue("stage");
      planStart         = (datetime)(long)LoadValue("start");
      planTriggerSide   = (int)LoadValue("side");
      planSplit         = LoadValue("split") > 0.5;
      planTp1Reached    = LoadValue("tp1") > 0.5;
      planBreakevenDone = LoadValue("be") > 0.5;
      for(int k = 0; k < 3; k++)
      {
         planParts[k].ticket = (ulong)LoadValue("t" + IntegerToString(k));
         planParts[k].state  = (PART_STATE)(int)LoadValue("s" + IntegerToString(k));
         planParts[k].lots   = TicketLots(planParts[k].ticket);
      }
      Report(StringFormat("%s: carrying on with the same %s plan on %s after a restart (%s).",
                          BOT_NAME, planSide, _Symbol, StageText()));
      return true;
   }

   // A new plan. Make sure nothing of an earlier plan with this ID number is still running.
   int ownPositions = 0, ownOrders = 0;
   CountOwn(ownPositions, ownOrders);
   if(ownPositions > 0)
   {
      Report(StringFormat("%s: REFUSED to start a new plan on %s - %d position(s) from your previous plan (MagicNumber %s) are still open. "
                          "Let them finish or close them first, or put the previous plan's numbers back so the bot carries on looking after them.",
                          BOT_NAME, _Symbol, ownPositions, IntegerToString((long)MagicNumber)));
      return false;
   }
   if(ownOrders > 0)
   {
      int deleted = DeleteOwnOrders();
      Report(StringFormat("%s: CANCELLED the previous plan on %s (%d waiting order(s) deleted), because a new plan was entered.",
                          BOT_NAME, _Symbol, deleted));
   }
   DeleteSavedPlan();
   planStage = STAGE_NEW;
   return true;
}

void SavePlan()
{
   SaveValue("id",    (double)planId);
   SaveValue("stage", (double)planStage);
   SaveValue("start", (double)planStart);
   SaveValue("side",  (double)planTriggerSide);
   SaveValue("split", planSplit ? 1.0 : 0.0);
   SaveValue("tp1",   planTp1Reached ? 1.0 : 0.0);
   SaveValue("be",    planBreakevenDone ? 1.0 : 0.0);
   for(int k = 0; k < 3; k++)
   {
      SaveValue("t" + IntegerToString(k), (double)planParts[k].ticket);
      SaveValue("s" + IntegerToString(k), (double)planParts[k].state);
   }
   GlobalVariablesFlush();                  // write them to disk now, not only when MT5 closes
}

void   SaveValue(const string key, const double value) { GlobalVariableSet(planSaveName + key, value); }
double LoadValue(const string key)                     { return GlobalVariableGet(planSaveName + key); }
void   DeleteSavedPlan()                                { GlobalVariablesDeleteAll(planSaveName); }

//==================================================================
// SMALL HELPERS
//==================================================================

// The price the trigger watches: the Bid for a buy, the Ask for a sell.
double WatchedPrice(const MqlTick &tick) { return planIsBuy ? tick.bid : tick.ask; }
string WatchedName()                     { return planIsBuy ? "Bid" : "Ask"; }

// True once the price has reached the stop loss (a buy's stop is hit by the Bid, a sell's by the Ask).
bool StopReached(const MqlTick &tick)    { return planIsBuy ? tick.bid <= planStop : tick.ask >= planStop; }

// True once the price has reached a target (the same prices that close a take profit).
bool PriceReached(const MqlTick &tick, const double price) { return planIsBuy ? tick.bid >= price : tick.ask <= price; }

// When the plan is cancelled if it hasn't been triggered.
datetime ExpiryTime() { return planStart + (int)MathRound(PlanExpiryHours * 3600.0); }

string Px(const double price)        { return DoubleToString(price, _Digits); }
string MoneyText(const double money) { return StringFormat("%+.2f %s", money, AccountInfoString(ACCOUNT_CURRENCY)); }

// "TP1 part", or "the whole trade" when it wasn't split.
string PartName(const int k) { return planSplit ? "TP" + IntegerToString(k + 1) + " part" : "the whole trade"; }

// The sizes, for messages.
string PartsText()
{
   if(!planSplit)
      return StringFormat("%s lots in ONE position with its target at TP2 %s (too small to split: every part must be at least %s lots)",
                          LotsToString(_Symbol, planParts[1].lots), Px(planTarget[1]),
                          LotsToString(_Symbol, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN)));
   string text = "";
   for(int k = 0; k < 3; k++)
      if(planParts[k].state != PART_UNUSED)
         text += (text == "" ? "" : ", ") + StringFormat("%s lots for TP%d %s", LotsToString(_Symbol, planParts[k].lots), k + 1, Px(planTarget[k]));
   return text;
}

string StageText()
{
   if(planStage == STAGE_WAITING)  return "waiting for the trigger";
   if(planStage == STAGE_ORDERING) return "triggered, placing the order";
   if(planStage == STAGE_ACTIVE)   return "order placed, looking after it";
   return "starting";
}

// True if any part is in this state.
bool AnyPart(const PART_STATE state)
{
   for(int k = 0; k < 3; k++)
      if(planParts[k].state == state)
         return true;
   return false;
}

// True if any part of the plan ever filled (so something was really traded).
bool PlanHasTraded()
{
   for(int k = 0; k < 3; k++)
   {
      if(planParts[k].ticket == 0)
         continue;
      if(planParts[k].state == PART_OPEN)
         return true;
      if(HistorySelectByPosition(planParts[k].ticket) && HistoryDealsTotal() > 0)
         return true;
   }
   return false;
}

// The money made or lost by all of the plan's positions together, costs included.
double PlanResult()
{
   double total = 0.0;
   for(int k = 0; k < 3; k++)
   {
      double closedLots = 0.0, closePrice = 0.0, money = 0.0;
      ENUM_DEAL_REASON reason = DEAL_REASON_CLIENT;
      if(planParts[k].ticket > 0 && GetClosing(planParts[k].ticket, closedLots, closePrice, reason, money))
         total += money;
   }
   return total;
}

// The open position with this ID number (= the ticket of the order that opened it), or 0.
ulong FindPositionById(const ulong id)
{
   if(id == 0)
      return 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong position = PositionGetTicket(i);
      if(position > 0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER) == id)
         return position;
   }
   return 0;
}

// Where a part filled: its open position's price, or the history's.
double PartOpenPrice(const int k)
{
   ulong position = FindPositionById(planParts[k].ticket);
   if(position > 0 && PositionSelectByTicket(position))
      return PositionGetDouble(POSITION_PRICE_OPEN);
   if(HistorySelectByPosition(planParts[k].ticket))
   {
      for(int i = 0; i < HistoryDealsTotal(); i++)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal > 0 && (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY) == DEAL_ENTRY_IN)
            return HistoryDealGetDouble(deal, DEAL_PRICE);
      }
   }
   return planEntry;
}

// The size of a waiting order or open position, for messages after a restart.
double TicketLots(const ulong ticket)
{
   if(ticket == 0)
      return 0.0;
   if(OrderSelect(ticket))
      return OrderGetDouble(ORDER_VOLUME_CURRENT);
   ulong position = FindPositionById(ticket);
   if(position > 0 && PositionSelectByTicket(position))
      return PositionGetDouble(POSITION_VOLUME);
   return 0.0;
}

// True if a position on this symbol is open that is NOT one of this plan's parts.
bool OtherTradeOnSymbol()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong position = PositionGetTicket(i);
      if(position == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      ulong id   = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      bool  ours = false;
      for(int k = 0; k < 3; k++)
         if(planParts[k].ticket != 0 && planParts[k].ticket == id)
            ours = true;
      if(!ours)
         return true;
   }
   return false;
}

// True if ANY order is waiting on this symbol (this bot's, another bot's, or yours).
bool HasPendingOrderOnSymbol(const string symbol)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);     // also "selects" the order so we can read it
      if(ticket > 0 && OrderGetString(ORDER_SYMBOL) == symbol)
         return true;
   }
   return false;
}

// Counts this bot's open positions and waiting orders on this symbol (matched by its ID number).
void CountOwn(int &positions, int &orders)
{
   positions = 0;
   orders    = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong position = PositionGetTicket(i);
      if(position > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == MagicNumber)
         positions++;
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol && (ulong)OrderGetInteger(ORDER_MAGIC) == MagicNumber)
         orders++;
   }
}

// Deletes this bot's waiting orders on this symbol. Returns how many were deleted.
int DeleteOwnOrders()
{
   int deleted = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol && (ulong)OrderGetInteger(ORDER_MAGIC) == MagicNumber &&
         safetyTrade.OrderDelete(ticket))
         deleted++;
   }
   return deleted;
}
//+------------------------------------------------------------------+
