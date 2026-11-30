//+------------------------------------------------------------------+
//|                                                  TradeSafety.mqh |
//|  Safety code shared by Breakout, IndexDip and PlanTrader (.mq5), |
//|  plus the closed-trade report that MyBot uses too.               |
//+------------------------------------------------------------------+
//
// WHAT THIS FILE IS
// -----------------
// The newer bots follow the same safety rules as MyBot (see CLAUDE.md).
// Instead of copying the same code into each bot, it lives here once, and
// each bot "includes" it: the line #include "TradeSafety.mqh" pastes this
// whole file into the bot when it is compiled.
//
// It has two parts.
//
// PART 1 (Breakout, IndexDip and PlanTrader):
//   - the safety settings (inputs) every bot shares,
//   - the demo-only check,
//   - the 3% daily loss limit (counts the WHOLE account),
//   - one trade per symbol, with a shared "lock" so two bots can never
//     both open a trade on the same symbol at the same moment,
//   - the lot size for 1% risk,
//   - opening a trade WITH its stop loss (the take profit is optional for
//     bots that close trades by their own exit rule),
//   - closing a trade by the bot's own exit rule,
//   - messages to the Experts log and to your phone.
//
// PART 2 (every bot, MyBot too):
//   - the CLOSED report: one message whenever one of the bot's own trades
//     closes, saying how it went and why it closed.
//
// MyBot is older and has its own copy of everything in part 1. So before
// its #include line it writes  #define TRADESAFETY_CLOSE_REPORT_ONLY,
// which tells the compiler to skip part 1 and only take part 2.
// (#ifndef ... #endif below means "only use this code if that name has NOT
// been defined".)
//
// Every function takes the symbol as a parameter, so one bot can look after
// several symbols at once (Breakout can trade a list of markets).
//+------------------------------------------------------------------+

#ifndef TRADESAFETY_CLOSE_REPORT_ONLY

//==================================================================
//==================================================================
//  PART 1: THE SHARED SAFETY CODE (not used by MyBot)
//==================================================================
//==================================================================

// CTrade is a helper from MetaTrader's standard library.
// It handles the fiddly details of sending buy and sell orders.
#include <Trade\Trade.mqh>

//==================================================================
// SAFETY INPUTS (the same in every bot that includes this file)
//==================================================================
input group "Safety"
input bool   AllowLiveTrading      = false; // Allow trading on a REAL-money account? (keep false while learning)
input double RiskPercent           = 1.0;   // % of balance lost if the stop loss is hit
input double DailyLossLimitPercent = 3.0;   // No new trades for the rest of the day after the account loses this % (0 = off)

input group "Notifications"
input bool   EnablePushNotifications = true; // Phone notification for every trade opened / closed and signal skipped

input group "When the market is closed"
input int    RetrySeconds          = 60;    // If the market is closed, try again every this many seconds

//==================================================================
// SHARED STATE
//==================================================================
CTrade   safetyTrade;                       // our order sender
ulong    safetyMagic          = 0;          // the bot's ID number, stamped on its trades
string   safetyBotName        = "";         // "Breakout", "IndexDip", ... used in messages
bool     safetyAccountChecked = false;      // true once the demo-only check has passed

// What happened when we tried to open a trade.
// (An "enum" is just a short list of named choices.)
enum TRADE_ATTEMPT
{
   ATTEMPT_FINISHED,        // the trade opened, or was skipped for good (the reason is already reported)
   ATTEMPT_MARKET_CLOSED    // the broker said the market is closed: worth trying again a bit later
};

//+------------------------------------------------------------------+
//| Call from the bot's OnInit. Checks the safety inputs, sets up    |
//| the order sender and does the demo-only check.                   |
//| Returns INIT_SUCCEEDED, or the code OnInit should return.        |
//+------------------------------------------------------------------+
int SafetyInit(const string botName, const ulong magic)
{
   safetyBotName = botName;
   safetyMagic   = magic;
   CloseReportInit(botName, magic);         // the closed-trade report (part 2) uses the same name and ID

   if(RiskPercent <= 0.0 || RiskPercent > 100.0)
   {
      Print(botName, ": RiskPercent must be between 0 and 100.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(DailyLossLimitPercent < 0.0 || DailyLossLimitPercent > 100.0)
   {
      Print(botName, ": DailyLossLimitPercent must be between 0 (off) and 100.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(RetrySeconds < 1)
   {
      Print(botName, ": RetrySeconds must be 1 or more.");
      return INIT_PARAMETERS_INCORRECT;
   }

   safetyTrade.SetExpertMagicNumber(magic); // tag our trades with our ID
   safetyTrade.SetDeviationInPoints(10);    // accept a little price movement while sending

   // Demo-only rule. MT5 only knows for sure whether an account is demo or
   // real once it is connected. If it isn't connected yet we don't guess:
   // SafetyAccountReady() checks as soon as the connection is ready.
   safetyAccountChecked = false;
   if(IsAccountInfoReady())
   {
      if(!CheckAccountType())
         return INIT_FAILED;                // real-money account: stop here
   }
   else
      Print(botName, ": MT5 is not connected to your broker yet, so the account type can't be checked. ",
            "The bot will wait and check it as soon as MT5 connects.");

   // Phone notifications need MT5 set up with your phone's MetaQuotes ID.
   if(EnablePushNotifications && !MQLInfoInteger(MQL_TESTER))
   {
      if(!TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED) || !TerminalInfoInteger(TERMINAL_MQID))
         Print(botName, ": phone notifications are ON in the bot, but MT5 isn't set up to send them. ",
               "Go to Tools > Options > Notifications, tick 'Enable Push notifications' and enter your MetaQuotes ID.");
   }
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Call at the start of OnTick/OnTimer. Returns true when the bot   |
//| may work. Until MT5 is connected it returns false (the bot does  |
//| nothing). If the account turns out to be real money (and        |
//| AllowLiveTrading is false), the bot removes itself.              |
//+------------------------------------------------------------------+
bool SafetyAccountReady()
{
   if(safetyAccountChecked)
      return true;
   if(!IsAccountInfoReady())
      return false;                         // still not connected: keep waiting
   if(!CheckAccountType())
   {
      ExpertRemove();                       // real-money account: take the bot off the chart
      return false;
   }
   Print(safetyBotName, ": connected. Account: ", AccountTypeText(), ". Now watching for signals.");
   return true;
}

//+------------------------------------------------------------------+
//| True when MT5 is connected, so the account details can be        |
//| trusted. Always true in the Strategy Tester.                     |
//+------------------------------------------------------------------+
bool IsAccountInfoReady()
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;
   return TerminalInfoInteger(TERMINAL_CONNECTED) != 0 && AccountInfoInteger(ACCOUNT_LOGIN) != 0;
}

//+------------------------------------------------------------------+
//| Applies the demo-only rule. Returns false (and prints why) if    |
//| the bot must stop; true (and remembers it) if it may run.        |
//+------------------------------------------------------------------+
bool CheckAccountType()
{
   if(!IsAccountAllowed())
   {
      Print(safetyBotName, ": STOPPED. This is a ", AccountTypeText(),
            " account and AllowLiveTrading is false. Please use a demo account.");
      return false;
   }
   if(!IsDemoOrTester())
      Print(safetyBotName, ": WARNING! AllowLiveTrading is true and this is a ", AccountTypeText(),
            " account. The bot WILL trade real money.");
   safetyAccountChecked = true;
   return true;
}

//+------------------------------------------------------------------+
//| True on a demo account or in the Strategy Tester (pretend money).|
//+------------------------------------------------------------------+
bool IsDemoOrTester()
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;
   return (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO;
}

//+------------------------------------------------------------------+
//| Demo/tester is always allowed; anything else only if            |
//| AllowLiveTrading is true. (Contest accounts count as "not demo".)|
//+------------------------------------------------------------------+
bool IsAccountAllowed()
{
   return IsDemoOrTester() || AllowLiveTrading;
}

//+------------------------------------------------------------------+
//| A readable name for the account type, for messages.              |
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
//| True if the bot may send or change trades right now: the "Algo   |
//| Trading" button is on and "Allow Algo Trading" is ticked in the  |
//| bot's settings. (Always true in the Tester.)                     |
//+------------------------------------------------------------------+
bool AlgoTradingAllowed()
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;
   return TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && MQLInfoInteger(MQL_TRADE_ALLOWED) != 0;
}

//+------------------------------------------------------------------+
//| Daily loss limit. Adds up today's closed trades (profit, swap,   |
//| commission, fees) plus the current profit/loss of every open     |
//| trade, for the WHOLE account: every symbol, every bot, and       |
//| trades you opened by hand. Returns true (and fills in whyNot)    |
//| once today's loss reaches DailyLossLimitPercent of the balance   |
//| the day started with. "Today" starts at midnight server time.    |
//+------------------------------------------------------------------+
bool DailyLossLimitReached(string &whyNot)
{
   if(DailyLossLimitPercent <= 0.0)
      return false;                         // switched off

   datetime now      = TimeCurrent();
   datetime dayStart = now - (now % 86400); // 86400 seconds = 1 day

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
//| True if ANY trade is open on this symbol: this bot's, another    |
//| bot's, or one you opened by hand. Used for "one trade per symbol".|
//+------------------------------------------------------------------+
bool HasOpenPositionOnSymbol(const string symbol)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);  // also "selects" the position so we can read it
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == symbol)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Ticket number of THIS bot's open trade on this symbol (matched   |
//| by symbol AND the bot's ID number), or 0 if there is none.       |
//| The exit rule only ever closes trades found here, so it never    |
//| touches trades you opened by hand or other bots' trades.         |
//+------------------------------------------------------------------+
ulong FindOwnPosition(const string symbol)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == safetyMagic)
         return ticket;
   }
   return 0;
}

//+------------------------------------------------------------------+
//| THE SYMBOL LOCK                                                  |
//| A shared note kept by MT5 (a "global variable of the terminal",  |
//| see them with F3) that every bot can read: 0 = free, otherwise   |
//| the time a bot took it. GlobalVariableSetOnCondition changes it  |
//| in one single step, so two bots can never both take it.          |
//| It has the same name as MyBot's lock, so MyBot, Breakout,        |
//| IndexDip and PlanTrader all respect each other on the same symbol.|
//+------------------------------------------------------------------+
string SymbolLockName(const string symbol)
{
   return "MyBot.lock." + symbol;
}

//+------------------------------------------------------------------+
//| Takes the symbol's lock, waiting up to 5 seconds if another bot  |
//| holds it. Returns false if it couldn't be taken.                 |
//+------------------------------------------------------------------+
bool TakeSymbolLock(const string symbol)
{
   string name = SymbolLockName(symbol);

   // Create the note if it doesn't exist yet. "Temp" = MT5 deletes it when
   // MT5 closes, so a lock can never be left behind after a restart.
   if(!GlobalVariableCheck(name) && !GlobalVariableTemp(name) && !GlobalVariableCheck(name))
   {
      Print(safetyBotName, ": could not create the shared lock for ", symbol, " (error ", GetLastError(), ").");
      return false;
   }

   for(int attempt = 0; attempt < 50; attempt++)
   {
      double now = (double)TimeLocal();
      if(GlobalVariableSetOnCondition(name, now, 0.0))
         return true;                       // it was free: now it's ours

      // Held for more than 30 seconds? The bot holding it must have stopped
      // half-way (for example it was removed from its chart): take it over.
      double heldSince = GlobalVariableGet(name);
      if(heldSince > 0.0 && now - heldSince > 30.0 && GlobalVariableSetOnCondition(name, now, heldSince))
         return true;

      Sleep(100);                           // wait a tenth of a second, then try again
   }
   return false;
}

//+------------------------------------------------------------------+
//| Hands the symbol's lock back so other bots can use it.           |
//+------------------------------------------------------------------+
void ReleaseSymbolLock(const string symbol)
{
   GlobalVariableSet(SymbolLockName(symbol), 0.0);
}

//+------------------------------------------------------------------+
//| Opens a trade, after running every safety check.                 |
//|   slDistance: how far the stop loss is from the entry price      |
//|               (must be more than 0: every trade gets a stop loss)|
//|   tpDistance: how far the take profit is, or 0 for NO take       |
//|               profit (only for bots that close trades by their   |
//|               own exit rule).                                    |
//| Reports exactly one line: "OPENED" or "SKIPPED" + reason. The    |
//| one exception: if the broker says the market is closed, it       |
//| reports nothing and returns ATTEMPT_MARKET_CLOSED, so the caller |
//| can try again later.                                             |
//+------------------------------------------------------------------+
TRADE_ATTEMPT OpenTrade(const string symbol, const ENUM_ORDER_TYPE orderType,
                        const double slDistance, const double tpDistance)
{
   string side = SideText(orderType);

   // --- Check 1: connected, and the demo-only rule (fresh, every time) -
   if(!IsAccountInfoReady())
   {
      PrintSkip(symbol, side, "MT5 is not connected to the broker, so the account type can't be confirmed");
      return ATTEMPT_FINISHED;
   }
   if(!IsAccountAllowed())
   {
      PrintSkip(symbol, side, "this is a " + AccountTypeText() + " account and AllowLiveTrading is false");
      return ATTEMPT_FINISHED;
   }

   // --- Check 2: is automated trading switched on? ------------------
   if(!MQLInfoInteger(MQL_TESTER))
   {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      {
         PrintSkip(symbol, side, "the 'Algo Trading' button in the MT5 toolbar is turned off");
         return ATTEMPT_FINISHED;
      }
      if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
      {
         PrintSkip(symbol, side, "'Allow Algo Trading' is not ticked in this bot's settings");
         return ATTEMPT_FINISHED;
      }
   }

   // --- Check 3: daily loss limit (whole account) --------------------
   string limitReason = "";
   if(DailyLossLimitReached(limitReason))
   {
      PrintSkip(symbol, side, limitReason);
      return ATTEMPT_FINISHED;
   }

   // --- Take the symbol's lock, then do the rest ---------------------
   if(!TakeSymbolLock(symbol))
   {
      PrintSkip(symbol, side, "another bot is opening a trade on " + symbol + " right now");
      return ATTEMPT_FINISHED;
   }
   TRADE_ATTEMPT outcome = OpenTradeWhileLocked(symbol, orderType, slDistance, tpDistance);
   ReleaseSymbolLock(symbol);
   return outcome;
}

//+------------------------------------------------------------------+
//| The rest of OpenTrade. Only called while holding the lock.       |
//+------------------------------------------------------------------+
TRADE_ATTEMPT OpenTradeWhileLocked(const string symbol, const ENUM_ORDER_TYPE orderType,
                                   const double slDistance, const double tpDistance)
{
   bool   isBuy  = (orderType == ORDER_TYPE_BUY);
   string side   = SideText(orderType);
   int    digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double point  = SymbolInfoDouble(symbol, SYMBOL_POINT);

   // --- Check 4: only one trade at a time on this symbol ------------
   if(HasOpenPositionOnSymbol(symbol))
   {
      PrintSkip(symbol, side, "a trade is already open on " + symbol);
      return ATTEMPT_FINISHED;
   }

   // --- Check 5: every trade must have a stop loss -------------------
   if(slDistance <= 0.0)
   {
      PrintSkip(symbol, side, "the stop loss distance came out as zero, so the trade can't have a stop loss");
      return ATTEMPT_FINISHED;
   }

   // --- Work out entry, stop loss and (optional) take profit ---------
   MqlTick tick;
   if(!SymbolInfoTick(symbol, tick))
   {
      PrintSkip(symbol, side, "could not get the current price");
      return ATTEMPT_FINISHED;
   }
   // A BUY opens at the Ask price; its SL goes BELOW (and any TP ABOVE).
   // A SELL opens at the Bid price; its SL goes ABOVE (and any TP BELOW).
   double entry = isBuy ? tick.ask : tick.bid;
   double sl    = RoundToTick(symbol, isBuy ? entry - slDistance : entry + slDistance);
   double tp    = 0.0;                      // 0 = no take profit
   if(tpDistance > 0.0)
      tp = RoundToTick(symbol, isBuy ? entry + tpDistance : entry - tpDistance);

   // --- Check 6: broker's minimum stop distance ----------------------
   // A BUY closes at the Bid price, a SELL at the Ask price, so the
   // distances are measured from there.
   double minDistance = (double)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL) * point;
   double closePrice  = isBuy ? tick.bid : tick.ask;
   double slGap       = isBuy ? closePrice - sl : sl - closePrice;
   double tpGap       = (tp > 0.0) ? (isBuy ? tp - closePrice : closePrice - tp) : DBL_MAX;
   if(slGap <= minDistance || tpGap <= minDistance)
   {
      PrintSkip(symbol, side, "the stop loss or take profit would be closer to price than the broker allows");
      return ATTEMPT_FINISHED;
   }

   // --- Check 7: lot size that risks RiskPercent ---------------------
   string whyNot      = "";
   double moneyAtRisk = 0.0;
   double lots        = CalculateLotSize(symbol, orderType, entry, sl, moneyAtRisk, whyNot);
   if(lots <= 0.0)
   {
      PrintSkip(symbol, side, whyNot);
      return ATTEMPT_FINISHED;
   }

   // --- Check 8: enough free margin? ---------------------------------
   // "Margin" is the deposit the broker holds while a trade is open.
   double marginNeeded = 0.0;
   if(!OrderCalcMargin(orderType, symbol, lots, entry, marginNeeded))
   {
      PrintSkip(symbol, side, "could not work out the margin needed (error " + IntegerToString(GetLastError()) + ")");
      return ATTEMPT_FINISHED;
   }
   if(marginNeeded > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      PrintSkip(symbol, side, "not enough free margin for " + LotsToString(symbol, lots) + " lots");
      return ATTEMPT_FINISHED;
   }

   // --- All checks passed: send the order WITH its stop loss ---------
   safetyTrade.SetTypeFillingBySymbol(symbol);  // an order filling type this broker accepts
   string comment = safetyBotName + " " + side;
   bool   sent    = isBuy ? safetyTrade.Buy(lots,  symbol, entry, sl, tp, comment)
                          : safetyTrade.Sell(lots, symbol, entry, sl, tp, comment);
   uint   result  = safetyTrade.ResultRetcode();
   bool   worked  = sent && (result == TRADE_RETCODE_DONE || result == TRADE_RETCODE_DONE_PARTIAL ||
                             result == TRADE_RETCODE_PLACED);
   if(!worked)
   {
      // "Market closed" is worth trying again later, so it's not a skip yet.
      if(result == TRADE_RETCODE_MARKET_CLOSED)
         return ATTEMPT_MARKET_CLOSED;
      PrintSkip(symbol, side, "the broker rejected the order: " + safetyTrade.ResultRetcodeDescription() +
                              " (code " + IntegerToString((int)result) + ")");
      return ATTEMPT_FINISHED;
   }

   // MT5 can take a moment to add a new trade to its list of open trades.
   // Wait for it (at most 3 seconds) before the lock is handed back.
   for(int i = 0; i < 30 && !HasOpenPositionOnSymbol(symbol); i++)
      Sleep(100);

   double filledAt = safetyTrade.ResultPrice();
   if(filledAt <= 0.0)
      filledAt = entry;
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double actualRiskPercent = (balance > 0.0) ? moneyAtRisk / balance * 100.0 : 0.0;

   Report(StringFormat("%s: OPENED %s %s lots on %s at %s | SL %s | TP %s | risk %.2f %s (%.2f%% of balance)",
                       safetyBotName, side, LotsToString(symbol, lots), symbol,
                       DoubleToString(filledAt, digits), DoubleToString(sl, digits),
                       (tp > 0.0) ? DoubleToString(tp, digits) : "none (exit rule)",
                       moneyAtRisk, AccountInfoString(ACCOUNT_CURRENCY), actualRiskPercent));
   return ATTEMPT_FINISHED;
}

//+------------------------------------------------------------------+
//| Closes one of this bot's trades because its exit rule says so.   |
//| exitReason is a short explanation for the message.               |
//| Returns true when the trade is closed (or was already gone);     |
//| false if it couldn't be closed right now (the caller tries again |
//| later, for example when the market was closed).                  |
//| The "CLOSED" message itself comes from the closed-trade report   |
//| (part 2), which gets told the exit reason first.                 |
//+------------------------------------------------------------------+
bool CloseOwnTrade(const string symbol, const ulong ticket, const string exitReason)
{
   if(!PositionSelectByTicket(ticket))
      return true;                          // already gone (for example its stop loss was hit)

   string side       = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? "BUY" : "SELL";
   ulong  positionId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);

   if(!AlgoTradingAllowed())
   {
      Print(safetyBotName, ": the exit rule says close the ", side, " trade on ", symbol,
            ", but Algo Trading is switched off. Will try again in ", RetrySeconds, " seconds.");
      return false;
   }

   // Tell the closed-trade report WHY, before closing, so its message can
   // say "exit rule (...)" however quickly MT5 reports the close.
   RememberExitReason(positionId, exitReason);

   safetyTrade.SetTypeFillingBySymbol(symbol);
   bool sent   = safetyTrade.PositionClose(ticket);
   uint result = safetyTrade.ResultRetcode();
   if(!sent || (result != TRADE_RETCODE_DONE && result != TRADE_RETCODE_DONE_PARTIAL && result != TRADE_RETCODE_PLACED))
   {
      TakeExitReason(positionId);           // it didn't close, so forget the reason again
      Print(safetyBotName, ": could not close the ", side, " trade on ", symbol, " (",
            safetyTrade.ResultRetcodeDescription(), "). Will try again in ", RetrySeconds, " seconds.");
      return false;
   }

   // Wait (at most 3 seconds) until MT5 has removed it from the open trades,
   // so a new trade on this symbol isn't blocked by a trade that's already closed.
   for(int i = 0; i < 30 && PositionSelectByTicket(ticket); i++)
      Sleep(100);

   // Send the CLOSED message now (entry, close, result, why). If MT5 hasn't
   // put the closing deal in its history yet, the next trade event or the
   // once-a-minute check sends it instead.
   ReportClosedTrades();
   return true;
}

//+------------------------------------------------------------------+
//| Lot size so that hitting the stop loss loses RiskPercent of the  |
//| balance. Returns 0 (and fills in whyNot) if no valid size exists.|
//+------------------------------------------------------------------+
double CalculateLotSize(const string symbol, const ENUM_ORDER_TYPE orderType, const double entry,
                        const double sl, double &moneyAtRisk, string &whyNot)
{
   // How much money we are willing to lose on this trade.
   double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * RiskPercent / 100.0;

   // How much ONE full lot would lose between entry and stop loss.
   // OrderCalcProfit works this out, including any currency conversion
   // (for example yen into dollars). The answer is negative (a loss).
   double profitOneLot = 0.0;
   if(!OrderCalcProfit(orderType, symbol, 1.0, entry, sl, profitOneLot))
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

   double idealLots = riskMoney / lossOneLot;
   double minLot    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double lotStep   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0.0)
   {
      whyNot = "the broker's lot step for " + symbol + " is not valid";
      return 0.0;
   }

   // Round DOWN to the lot step, so we never risk MORE than RiskPercent.
   // (The tiny 0.0000001 stops computer maths turning 3.0 into 2.9999999.)
   double lots = MathFloor(idealLots / lotStep + 0.0000001) * lotStep;
   if(lots > maxLot)
      lots = maxLot;                        // only ever makes the risk smaller
   lots = NormalizeDouble(lots, LotDigits(lotStep));

   if(lots < minLot)
   {
      whyNot = StringFormat("risking %.2f%% needs %.4f lots, but the broker's minimum is %s lots (that would risk too much)",
                            RiskPercent, idealLots, LotsToString(symbol, minLot));
      return 0.0;
   }
   moneyAtRisk = lossOneLot * lots;
   return lots;
}

//+------------------------------------------------------------------+
//| Copies the latest CLOSED-candle values of an indicator.          |
//| [0] = the candle that just closed, [1] = the one before, ...     |
//| Returns false if the data isn't ready yet.                       |
//+------------------------------------------------------------------+
bool ReadIndicator(const int handle, const int count, double &values[])
{
   ArraySetAsSeries(values, true);
   return CopyBuffer(handle, 0, 1, count, values) == count;   // start at 1 = last CLOSED candle
}

//+------------------------------------------------------------------+
//| Messages                                                         |
//+------------------------------------------------------------------+
string SideText(const ENUM_ORDER_TYPE orderType)
{
   return (orderType == ORDER_TYPE_BUY) ? "BUY" : "SELL";
}

void PrintSkip(const string symbol, const string side, const string reason)
{
   Report(safetyBotName + ": SKIPPED " + side + " signal on " + symbol + " - " + reason + ".");
}

//+------------------------------------------------------------------+
//| Prints a message in the Experts log and, if switched on, sends   |
//| it as a push notification to your phone.                         |
//+------------------------------------------------------------------+
void Report(const string message)
{
   Print(message);
   if(!EnablePushNotifications || MQLInfoInteger(MQL_TESTER))
      return;                               // switched off, or a backtest (never sends)

   // MT5 allows 255 characters per notification, and only about 2 per
   // second (10 per minute). If several bots send at the same moment and
   // MT5 says "too often", wait a second and try again (up to 3 tries).
   string text = StringSubstr(message, 0, 255);
   for(int attempt = 1; attempt <= 3; attempt++)
   {
      ResetLastError();
      if(SendNotification(text))
         return;
      int error = GetLastError();
      if(error != ERR_NOTIFICATION_TOO_FREQUENT)
      {
         Print(safetyBotName, ": could not send the phone notification (error ", error,
               "). Check Tools > Options > Notifications.");
         return;
      }
      if(attempt == 3)
      {
         Print(safetyBotName, ": MT5 says phone notifications are being sent too often, so this one ",
               "was not sent. The message above is still here in the log.");
         return;
      }
      Sleep(1000);
   }
}

//+------------------------------------------------------------------+
//| Rounds a price to the nearest price step the broker accepts.     |
//+------------------------------------------------------------------+
double RoundToTick(const string symbol, const double price)
{
   int    digits   = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double tickSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0)
      return NormalizeDouble(price, digits);
   return NormalizeDouble(MathRound(price / tickSize) * tickSize, digits);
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

string LotsToString(const string symbol, const double lots)
{
   return DoubleToString(lots, LotDigits(SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP)));
}

#endif // TRADESAFETY_CLOSE_REPORT_ONLY: the end of part 1


//==================================================================
//==================================================================
//  PART 2: THE CLOSED-TRADE REPORT (every bot, MyBot too)
//==================================================================
//==================================================================
//
// WHAT IT DOES
// When one of the bot's OWN trades closes, whatever closed it, the bot
// writes ONE line in the Experts log and (if switched on) sends it to your
// phone. For example:
//
//   MyBot: CLOSED SELL 0.05 lots on EURUSDm | entry 1.09397 | close 1.09033 |
//          +18.20 USD (+0.60% of balance) | why: take profit
//
// "why" is one of:
//   take profit      - price reached the take profit.
//   stop loss        - price reached the stop loss the trade opened with.
//   break-even stop  - price reached a stop loss that had been MOVED to the
//                      entry price or better (it shows the old and new stop).
//   exit rule (...)  - the bot closed it by its own exit rule, and why.
//   closed by hand   - you closed it (in MT5, the phone app or the website).
//   A few rarer ones: stop out (the broker closed it because the account
//   ran short of margin), closed by another bot or script.
//
// The money is the trade's real result with its costs (swap, commission,
// fees). The % compares it with the balance just before the trade closed.
//
// HOW A BOT USES IT (every bot already does this):
//   1. OnInit: CloseReportInit(name, magic). (SafetyInit in part 1 does it.)
//   2. OnInit: CloseReportWatch(symbol) for each symbol the bot looks after,
//      then ReportClosedTrades() once, to catch up on trades that closed
//      while the bot was off.
//   3. OnTradeTransaction (MT5 calls it whenever something happens to a
//      trade): ReportClosedTrades().
//   4. OnTick / OnTimer: ReportClosedTradesOncePerMinute(), a safety net in
//      case MT5 wasn't connected at the moment a trade closed.
//
// HOW IT FINDS CLOSED TRADES
// A "deal" is one buy or sell the broker carried out. Every trade has at
// least two: the deal that OPENED it and the deal that CLOSED it.
// ReportClosedTrades() looks through the last 7 days of the account's
// deals for closing deals on the bot's symbols. A closing deal belongs to
// this bot if the deal that opened the same trade carries the bot's ID
// number (its "magic number").
//
// NEVER TWICE
// Several copies of a bot can run at once (MyBot on four charts, say), and
// every copy hears about every trade. So for each symbol MT5 keeps a shared
// note (a "global variable of the terminal": see them with F3) holding the
// ticket number of the last close reported. Ticket numbers only ever go up.
// A copy may only report a close if it raises the note to that close's
// ticket number, and that change happens in one single step, so only ONE
// copy can ever win. The note is kept when MT5 closes, so a bot that
// starts again knows which closes were already reported.
//
// MYBOT
// MyBot only takes this part (see the top of this file). It has its own
// Report() and LotDigits(), which work just like the ones in part 1, and
// this part uses whichever one the bot has.
//+------------------------------------------------------------------+

string   closeBotName   = "";               // "MyBot", "Breakout", ... used in the message
ulong    closeMagic     = 0;                // the bot's ID number
string   closeSymbols[];                    // the symbols this bot looks after
ulong    closeLastSeen[];                   // for each of those symbols: the newest closing deal this copy has already dealt with
datetime closeNextCheck = 0;                // when the once-a-minute safety net may look again

// Exit-rule reasons, kept from the moment the bot closes a trade until the
// close is reported. Entry number i in both lists belongs together.
ulong    closeExitIds[];                    // the trade's ID number ("position ID")
string   closeExitTexts[];                  // why the exit rule closed it

//+------------------------------------------------------------------+
//| Call once from OnInit (SafetyInit does it for the bots that use  |
//| part 1). botName goes in the message; magic is the bot's ID.     |
//+------------------------------------------------------------------+
void CloseReportInit(const string botName, const ulong magic)
{
   closeBotName   = botName;
   closeMagic     = magic;
   closeNextCheck = 0;
   // MT5 keeps a bot's variables when only its settings or the chart's
   // timeframe change, so the lists are emptied here on purpose.
   ArrayResize(closeSymbols, 0);
   ArrayResize(closeLastSeen, 0);
   ArrayResize(closeExitIds, 0);
   ArrayResize(closeExitTexts, 0);
}

//+------------------------------------------------------------------+
//| Adds a symbol whose closed trades this bot reports. Call it in   |
//| OnInit for every symbol the bot looks after.                     |
//+------------------------------------------------------------------+
void CloseReportWatch(const string symbol)
{
   if(CloseSymbolIndex(symbol) >= 0)
      return;                               // already on the list

   // Where to start looking. Normally right after the last close reported
   // on this symbol (the shared note), so trades that closed while the bot
   // was off are reported now. The very first time there is no note yet:
   // start from the newest deal in the history, so old trades are left out.
   // (A backtest always starts fresh and never uses the note.)
   bool   tester = (MQLInfoInteger(MQL_TESTER) != 0);
   string note   = CloseNoteName(symbol);
   ulong  start  = 0;
   if(!tester && GlobalVariableCheck(note))
      start = (ulong)GlobalVariableGet(note);
   else
   {
      start = NewestDealTicket();
      if(!tester)
         GlobalVariableSet(note, (double)start);
   }

   int k = ArraySize(closeSymbols);
   ArrayResize(closeSymbols, k + 1);
   ArrayResize(closeLastSeen, k + 1);
   closeSymbols[k]  = symbol;
   closeLastSeen[k] = start;
}

//+------------------------------------------------------------------+
//| Looks for this bot's trades that closed since the last look and  |
//| reports each one (oldest first). Safe to call as often as you    |
//| like: a close is only ever reported once.                        |
//+------------------------------------------------------------------+
void ReportClosedTrades()
{
   if(closeBotName == "" || ArraySize(closeSymbols) == 0)
      return;                               // not set up (yet)

   // --- 1. Collect the new closing deals on our symbols ---------------
   // They are only collected here and reported in step 2, because each
   // report looks up more history, which would replace this list.
   datetime now  = TimeTradeServer();
   datetime from = (now > 7 * 86400) ? now - 7 * 86400 : 0;
   if(!HistorySelect(from, now + 86400))
      return;

   ulong deals[];
   int   total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
         continue;
      int s = CloseSymbolIndex(HistoryDealGetString(deal, DEAL_SYMBOL));
      if(s < 0 || deal <= closeLastSeen[s])
         continue;                          // not one of our symbols, or already dealt with
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;                          // not a closing deal
      int n = ArraySize(deals);
      ArrayResize(deals, n + 1);
      deals[n] = deal;
   }

   int found = ArraySize(deals);
   if(found == 0)
      return;
   ArraySort(deals);                        // smallest ticket = oldest first (several can close in the same second)

   // Read each deal's trade ID and symbol while this list is still selected.
   ulong positions[];
   int   symbolIndex[];
   ArrayResize(positions, found);
   ArrayResize(symbolIndex, found);
   for(int j = 0; j < found; j++)
   {
      positions[j]   = (ulong)HistoryDealGetInteger(deals[j], DEAL_POSITION_ID);
      symbolIndex[j] = CloseSymbolIndex(HistoryDealGetString(deals[j], DEAL_SYMBOL));
   }

   // --- 2. Report them -----------------------------------------------
   for(int j = 0; j < found; j++)
   {
      if(!ReportOneClose(deals[j], positions[j]))
         return;                            // its history isn't ready yet: try again next time, from this one
      if(deals[j] > closeLastSeen[symbolIndex[j]])
         closeLastSeen[symbolIndex[j]] = deals[j];
   }
}

//+------------------------------------------------------------------+
//| The safety net: ReportClosedTrades(), at most once a minute.     |
//| Call it from OnTick / OnTimer.                                   |
//+------------------------------------------------------------------+
void ReportClosedTradesOncePerMinute()
{
   if(MQLInfoInteger(MQL_TESTER))
      return;                               // in a backtest OnTradeTransaction never misses a close
   if(TimeLocal() < closeNextCheck)
      return;
   closeNextCheck = TimeLocal() + 60;
   ReportClosedTrades();
}

//+------------------------------------------------------------------+
//| Reports ONE closing deal, if it belongs to this bot and no other |
//| copy has reported it yet. Returns false only if the history      |
//| isn't ready yet (then it is tried again later).                  |
//+------------------------------------------------------------------+
bool ReportOneClose(const ulong closeDeal, const ulong positionId)
{
   // Select every deal and order of this one trade.
   if(!HistorySelectByPosition(positionId))
      return false;

   // --- Read the opening deal(s) and this closing deal ----------------
   bool   haveOpen   = false, haveClose = false;
   bool   isBuy      = true;
   ulong  openMagic  = 0, openOrder = 0;
   double openLots   = 0.0, openValue = 0.0, openCosts = 0.0, firstStop = 0.0;
   string symbol     = "";
   double closeLots  = 0.0, closePrice = 0.0, closeMoney = 0.0, stopAtClose = 0.0;
   datetime closeTime = 0;
   ENUM_DEAL_REASON reason = DEAL_REASON_CLIENT;

   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
         continue;
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
      {
         double lots = HistoryDealGetDouble(deal, DEAL_VOLUME);
         if(!haveOpen)
         {
            // The first opening deal says who opened the trade, which way,
            // and with which stop loss.
            isBuy     = (HistoryDealGetInteger(deal, DEAL_TYPE) == DEAL_TYPE_BUY);
            openMagic = (ulong)HistoryDealGetInteger(deal, DEAL_MAGIC);
            openOrder = (ulong)HistoryDealGetInteger(deal, DEAL_ORDER);
            firstStop = HistoryDealGetDouble(deal, DEAL_SL);
            haveOpen  = true;
         }
         openLots  += lots;
         openValue += HistoryDealGetDouble(deal, DEAL_PRICE) * lots;
         openCosts += HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
      }
      else if(deal == closeDeal)
      {
         haveClose   = true;
         symbol      = HistoryDealGetString(deal, DEAL_SYMBOL);
         closeLots   = HistoryDealGetDouble(deal, DEAL_VOLUME);
         closePrice  = HistoryDealGetDouble(deal, DEAL_PRICE);
         closeMoney  = HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) +
                       HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
         stopAtClose = HistoryDealGetDouble(deal, DEAL_SL);   // the stop loss the trade had when it closed
         closeTime   = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
         reason      = (ENUM_DEAL_REASON)HistoryDealGetInteger(deal, DEAL_REASON);
      }
   }
   if(!haveClose)
      return false;                         // MT5 is still updating its history: try again later
   if(!haveOpen || openLots <= 0.0)
      return true;                          // can't tell who opened it, so it can't be ours to report
   if(openMagic != closeMagic)
      return true;                          // opened by hand or by another bot: not ours

   // Backup for the stop loss the trade opened with: the opening order's.
   if(firstStop <= 0.0 && openOrder > 0)
      firstStop = HistoryOrderGetDouble(openOrder, ORDER_SL);

   // --- Only one copy of the bot may report it ------------------------
   if(!ClaimClose(symbol, closeDeal))
      return true;                          // another copy has already reported this close

   // --- Work out the numbers and send the message ---------------------
   int    digits   = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double entry    = openValue / openLots;  // the entry price (an average, in case it filled in pieces)
   // The closing deal's result, plus its share of any cost paid when the
   // trade opened (all of it, unless only part of the trade closed here).
   double money    = closeMoney + openCosts * (closeLots / openLots);
   string why      = CloseReasonText(reason, positionId, isBuy, entry, firstStop, stopAtClose, closePrice, symbol);
   double before   = BalanceBeforeDeal(closeDeal, money);
   double percent  = (before > 0.0) ? money / before * 100.0 : 0.0;
   string lotsText = DoubleToString(closeLots, LotDigits(SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP)));

   // If the trade closed a while ago (MT5 or the bot was off), say when.
   string late = "";
   if(TimeTradeServer() - closeTime > 120)
      late = " | closed " + TimeToString(closeTime, TIME_DATE | TIME_MINUTES) + " server time (reported late)";

   Report(StringFormat("%s: CLOSED %s %s lots on %s | entry %s | close %s | %+.2f %s (%+.2f%% of balance) | why: %s%s",
                       closeBotName, isBuy ? "BUY" : "SELL", lotsText, symbol,
                       DoubleToString(entry, digits), DoubleToString(closePrice, digits),
                       money, AccountInfoString(ACCOUNT_CURRENCY), percent, why, late));
   return true;
}

//+------------------------------------------------------------------+
//| The "why" part of the message.                                   |
//|   firstStop   = the stop loss the trade opened with              |
//|   stopAtClose = the stop loss it had when it closed              |
//+------------------------------------------------------------------+
string CloseReasonText(const ENUM_DEAL_REASON reason, const ulong positionId, const bool isBuy, const double entry,
                       const double firstStop, const double stopAtClose, const double closePrice, const string symbol)
{
   int    digits   = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double half     = SymbolInfoDouble(symbol, SYMBOL_POINT) / 2.0;   // ignore differences smaller than half a point
   string exitText = TakeExitReason(positionId);                     // empty unless our exit rule closed it

   switch(reason)
   {
      case DEAL_REASON_TP:
         return "take profit";

      case DEAL_REASON_SL:
      {
         // Had the stop loss been moved since the trade opened?
         bool moved = (firstStop > 0.0 && stopAtClose > 0.0 && MathAbs(stopAtClose - firstStop) > half);
         if(moved)
         {
            // Moved to the entry price or better = the trade could no longer lose: a break-even stop.
            bool protectsEntry = isBuy ? (stopAtClose >= entry - half) : (stopAtClose <= entry + half);
            return StringFormat("%s (stop loss moved from %s to %s)",
                                protectsEntry ? "break-even stop" : "stop loss",
                                DoubleToString(firstStop, digits), DoubleToString(stopAtClose, digits));
         }
         // If MT5 didn't record the stop loss at the close, the close price
         // tells us: a stop that closed at the entry or better had been moved.
         if(stopAtClose <= 0.0 && (isBuy ? closePrice >= entry - half : closePrice <= entry + half))
            return "break-even stop";
         return "stop loss";
      }

      case DEAL_REASON_EXPERT:
         return (exitText != "") ? "exit rule (" + exitText + ")" : "closed by a bot or script";
      case DEAL_REASON_SO:
         return "stop out (the broker closed it because the account ran short of margin)";
      case DEAL_REASON_CLIENT:
         return "closed by hand in MT5";
      case DEAL_REASON_MOBILE:
         return "closed by hand in the phone app";
      case DEAL_REASON_WEB:
         return "closed by hand on the MT5 website";
      default:
         break;
   }
   return "closed by the broker (" + EnumToString(reason) + ")";
}

//+------------------------------------------------------------------+
//| The account balance just before this closing deal: the sum of    |
//| every deal before it (deposits, and the results and costs of all |
//| earlier trades). Credit from the broker is not part of the       |
//| balance, so it is left out.                                      |
//+------------------------------------------------------------------+
double BalanceBeforeDeal(const ulong closeDeal, const double money)
{
   double before = 0.0;
   if(HistorySelect(0, TimeTradeServer() + 86400))
   {
      for(int i = 0; i < HistoryDealsTotal(); i++)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0 || deal >= closeDeal)
            continue;
         if(HistoryDealGetInteger(deal, DEAL_TYPE) == DEAL_TYPE_CREDIT)
            continue;
         before += HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) +
                   HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
      }
   }
   // Backup plan if the history doesn't add up: today's balance minus this trade's result.
   if(before <= 0.0)
      before = AccountInfoDouble(ACCOUNT_BALANCE) - money;
   return before;
}

//+------------------------------------------------------------------+
//| Tries to become THE copy that reports this close: raises the     |
//| symbol's shared note to the deal's ticket number in one single   |
//| step. Returns false if another copy already did.                 |
//+------------------------------------------------------------------+
bool ClaimClose(const string symbol, const ulong deal)
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;                          // a backtest runs only one copy: nothing to share

   string note = CloseNoteName(symbol);
   for(int attempt = 0; attempt < 100; attempt++)
   {
      if(!GlobalVariableCheck(note))
         GlobalVariableSet(note, 0.0);      // the note was deleted (for example with F3): make it again
      double last = GlobalVariableGet(note);
      if(last >= (double)deal)
         return false;                      // already reported by another copy
      if(GlobalVariableSetOnCondition(note, (double)deal, last))
      {
         GlobalVariablesFlush();            // save the note to disk now, in case MT5 closes unexpectedly
         return true;
      }
      // Another copy changed the note at the same moment: read it again.
   }
   return false;
}

//+------------------------------------------------------------------+
//| The shared note's name, for example                              |
//| "MyBot.closed.20261123.EURUSDm" (MT5 allows at most 63 letters). |
//+------------------------------------------------------------------+
string CloseNoteName(const string symbol)
{
   return StringSubstr("MyBot.closed." + IntegerToString((long)closeMagic) + "." + symbol, 0, 63);
}

//+------------------------------------------------------------------+
//| Ticket number of the newest deal in the account's history.       |
//+------------------------------------------------------------------+
ulong NewestDealTicket()
{
   ulong newest = 0;
   if(HistorySelect(0, TimeTradeServer() + 86400))
   {
      for(int i = 0; i < HistoryDealsTotal(); i++)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal > newest)
            newest = deal;
      }
   }
   return newest;
}

//+------------------------------------------------------------------+
//| Where a symbol is in closeSymbols[], or -1 if it isn't there.    |
//+------------------------------------------------------------------+
int CloseSymbolIndex(const string symbol)
{
   for(int i = 0; i < ArraySize(closeSymbols); i++)
      if(closeSymbols[i] == symbol)
         return i;
   return -1;
}

//+------------------------------------------------------------------+
//| Remembers why the exit rule is closing a trade (positionId = the |
//| trade's ID number), for the CLOSED message.                      |
//+------------------------------------------------------------------+
void RememberExitReason(const ulong positionId, const string reason)
{
   TakeExitReason(positionId);              // forget any older reason for the same trade
   int k = ArraySize(closeExitIds);
   ArrayResize(closeExitIds, k + 1);
   ArrayResize(closeExitTexts, k + 1);
   closeExitIds[k]   = positionId;
   closeExitTexts[k] = reason;
}

//+------------------------------------------------------------------+
//| Gives back (and forgets) the exit reason remembered for a trade, |
//| or "" if there is none.                                          |
//+------------------------------------------------------------------+
string TakeExitReason(const ulong positionId)
{
   int count = ArraySize(closeExitIds);
   for(int i = 0; i < count; i++)
   {
      if(closeExitIds[i] != positionId)
         continue;
      string reason = closeExitTexts[i];
      // Move the last entry into this place, then shorten the lists by one.
      closeExitIds[i]   = closeExitIds[count - 1];
      closeExitTexts[i] = closeExitTexts[count - 1];
      ArrayResize(closeExitIds, count - 1);
      ArrayResize(closeExitTexts, count - 1);
      return reason;
   }
   return "";
}
//+------------------------------------------------------------------+
