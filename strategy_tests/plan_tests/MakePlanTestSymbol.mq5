//+------------------------------------------------------------------+
//|                                           MakePlanTestSymbol.mq5 |
//|  Builds PLANTEST, a made-up market for testing PlanTrader.mq5.   |
//+------------------------------------------------------------------+
//
// WHAT THIS SCRIPT DOES
// ---------------------
// It creates a "custom symbol" (a market that only exists on your PC)
// called PLANTEST and fills it with made-up prices, tick by tick. The
// prices are drawn so that each test in this folder walks PlanTrader
// through particular steps: trigger, fill, targets, break-even, cancel...
// Because the prices are made up and fixed, every test does exactly the
// same thing every time you run it.
//
// PLANTEST copies its trading conditions (contract size, lot sizes, how
// orders are filled...) from a real symbol, XAUUSDm (gold) by default, so
// orders behave as they would at the broker. Its prices are near 2000,
// like gold, but they are NOT gold's real prices.
//
// Run it in a SEPARATE copy of MT5, never in your live one (see README).
// It only creates a symbol; it never trades.
//+------------------------------------------------------------------+
#property copyright "MyBot"
#property version   "1.00"
#property description "Builds PLANTEST: made-up prices for testing PlanTrader. Never trades."
#property script_show_inputs

input string NewSymbol = "PLANTEST";   // Name of the made-up market
input string CopyFrom  = "XAUUSDm";    // Real symbol whose trading conditions are copied

// The price path, as "date time, Bid price, spread". Between two lines the
// price moves in a straight line, one tick every 5 seconds. (The spread is
// the gap between the Bid and the Ask: Ask = Bid + spread.) When two lines
// are more than 12 hours apart (a weekend), there are no ticks between them.
string PATH[] =
{
   // Fri 30 Oct: a quiet day, so the tester has price history before the tests start.
   "2026.10.30 00:00:00, 2000.00, 0.20",
   "2026.10.30 06:00:00, 2001.00, 0.20",
   "2026.10.30 12:00:00, 1999.00, 0.20",
   "2026.10.30 18:00:00, 2000.50, 0.20",
   "2026.10.30 23:59:55, 2000.00, 0.20",

   // Mon 2 Nov - test 1: BUY plan that reaches all three targets.
   // Plan: trigger 1995, limit 1994, stop 1989, targets 2000 / 2005 / 2010.
   "2026.11.02 00:00:00, 2000.00, 0.20",
   "2026.11.02 01:00:00, 1995.00, 0.20",   // the Bid touches the trigger 1995
   "2026.11.02 01:30:00, 1997.00, 0.20",   // the buy limit at 1994 waits
   "2026.11.02 02:30:00, 1993.50, 0.20",   // the Ask comes down to 1994: filled
   "2026.11.02 03:30:00, 2001.00, 0.20",   // target 1 (2000): stop moves to break-even
   "2026.11.02 04:00:00, 1997.00, 0.20",   // a dip that stays above the entry
   "2026.11.02 05:00:00, 2006.00, 0.20",   // target 2 (2005)
   "2026.11.02 06:00:00, 2011.00, 0.20",   // target 3 (2010): plan finished
   "2026.11.02 12:00:00, 2011.00, 0.20",
   "2026.11.02 23:59:55, 2000.00, 0.20",

   // Tue 3 Nov - test 2: SELL plan. Target 1, then back up to the break-even stop.
   // Plan: trigger 2005 (the Ask), limit 2006, stop 2011, targets 2000 / 1995 / 1990.
   "2026.11.03 00:00:00, 2000.00, 0.20",
   "2026.11.03 01:00:00, 2004.80, 0.20",   // the Ask (2004.80 + 0.20) touches the trigger 2005
   "2026.11.03 01:30:00, 2003.00, 0.20",   // the sell limit at 2006 waits
   "2026.11.03 02:30:00, 2006.50, 0.20",   // the Bid goes up to 2006: filled
   "2026.11.03 03:30:00, 1999.50, 0.20",   // the Ask reaches target 1 (2000): stop moves to break-even
   "2026.11.03 05:00:00, 2007.00, 0.20",   // back up: the break-even stop (2006) closes the rest
   "2026.11.03 12:00:00, 2007.00, 0.20",
   "2026.11.03 23:59:55, 2000.00, 0.20",

   // Wed 4 Nov - test 3: BUY plan whose limit is already reachable when triggered,
   // so it fills straight away. Then the price falls to the stop loss.
   // Plan: trigger 1995, limit 1996, stop 1991, targets 2000 / 2004 / 2008.
   "2026.11.04 00:00:00, 2000.00, 0.20",
   "2026.11.04 01:00:00, 1995.00, 0.20",   // trigger; the Ask (1995.20) is already below the limit 1996
   "2026.11.04 01:30:00, 1997.50, 0.20",   // not far enough for target 1
   "2026.11.04 03:00:00, 1990.50, 0.20",   // down through the stop loss 1991
   "2026.11.04 12:00:00, 1990.50, 0.20",
   "2026.11.04 23:59:55, 2000.00, 0.20",

   // Thu 5 Nov - test 4: BUY plan with a very wide stop, so the trade is only
   // 0.02 lots: too small to split into three parts of at least 0.01 lots.
   // Plan: trigger 1995, limit 1994, stop 1944, targets 2000 / 2005 / 2010.
   "2026.11.05 00:00:00, 2000.00, 0.20",
   "2026.11.05 01:00:00, 1995.00, 0.20",   // trigger
   "2026.11.05 02:00:00, 1993.50, 0.20",   // filled at 1994
   "2026.11.05 03:00:00, 2001.00, 0.20",   // target 1 reached: stop moves to break-even
   "2026.11.05 04:00:00, 2006.00, 0.20",   // target 2 (2005) closes the one position
   "2026.11.05 05:00:00, 2011.00, 0.20",
   "2026.11.05 23:59:55, 2000.00, 0.20",

   // Fri 6 Nov - test 5: BUY plan where the price reaches the stop loss before
   // the order fills. For one moment the spread jumps to 2.70 (as it can at
   // night or around news): the Bid falls to 1991.80, below the stop 1992,
   // while the Ask (1994.50) stays above the limit 1994, so nothing fills.
   // Plan: trigger 1995, limit 1994, stop 1992, targets 2000 / 2005 / 2010.
   "2026.11.06 00:00:00, 2000.00, 0.20",
   "2026.11.06 01:00:00, 1995.00, 0.20",   // trigger: the buy limit at 1994 waits
   "2026.11.06 01:30:00, 1995.50, 0.20",
   "2026.11.06 01:59:55, 1995.40, 0.20",
   "2026.11.06 02:00:00, 1991.80, 2.70",   // the spread jumps: Bid 1991.80, Ask 1994.50
   "2026.11.06 02:00:05, 1995.40, 0.20",   // back to normal
   "2026.11.06 03:00:00, 1990.00, 0.20",   // later the price does fall through 1994 (the order must be gone by then)
   "2026.11.06 23:59:55, 2000.00, 0.20"
};

// The price path is read into these.
struct Waypoint
{
   datetime time;
   double   bid;
   double   spread;
};

//+------------------------------------------------------------------+
//| The script starts here.                                          |
//+------------------------------------------------------------------+
void OnStart()
{
   Progress("started", true);

   // --- 1. The real symbol whose trading conditions are copied --------
   if(!SymbolSelect(CopyFrom, true))
   {
      Progress("FAILED: the symbol " + CopyFrom + " was not found. Log in to the broker first.", false);
      return;
   }
   Sleep(2000);                             // give MT5 a moment to load its details

   // --- 2. Create PLANTEST (or reuse it if it is already there) -------
   bool isCustom = false;
   if(SymbolExist(NewSymbol, isCustom))
   {
      if(!isCustom)
      {
         Progress("FAILED: " + NewSymbol + " is a real symbol of the broker; choose another name.", false);
         return;
      }
      Progress(NewSymbol + " already exists: its prices are replaced", false);
   }
   else if(!CustomSymbolCreate(NewSymbol, "PlanTest", CopyFrom))
   {
      Progress("FAILED: could not create " + NewSymbol + " (error " + IntegerToString(GetLastError()) + ")", false);
      return;
   }

   CustomSymbolSetString(NewSymbol, SYMBOL_DESCRIPTION, "Made-up prices for testing PlanTrader (NOT real prices)");
   CustomSymbolSetInteger(NewSymbol, SYMBOL_SPREAD_FLOAT, true);           // use each tick's own spread
   CustomSymbolSetInteger(NewSymbol, SYMBOL_TRADE_MODE, SYMBOL_TRADE_MODE_FULL);
   // Open 24 hours, Monday to Friday, so no test order meets "market closed".
   for(int day = 1; day <= 5; day++)
   {
      CustomSymbolSetSessionQuote(NewSymbol, (ENUM_DAY_OF_WEEK)day, 0, 0, 86400);
      CustomSymbolSetSessionTrade(NewSymbol, (ENUM_DAY_OF_WEEK)day, 0, 0, 86400);
   }

   // --- 3. Build the ticks from the price path ------------------------
   Waypoint path[];
   if(!ReadPath(path))
      return;
   AddQuietDays(path, D'2026.11.09', 2);    // test 6: two quiet days, the trigger is never touched

   int     digits = (int)SymbolInfoInteger(NewSymbol, SYMBOL_DIGITS);
   MqlTick ticks[];
   int     count = 0;
   ArrayResize(ticks, 0, 200000);
   for(int i = 0; i < ArraySize(path); i++)
   {
      bool last   = (i == ArraySize(path) - 1);
      long length = last ? 0 : (long)(path[i + 1].time - path[i].time);
      if(last || length > 12 * 3600)
      {
         AddTick(ticks, count, path[i].time, path[i].bid, path[i].spread, digits);   // just this point
         continue;
      }
      for(long s = 0; s < length; s += 5)
      {
         double f = (double)s / (double)length;    // 0 at this point, close to 1 at the next one
         AddTick(ticks, count, path[i].time + (datetime)s,
                 path[i].bid + (path[i + 1].bid - path[i].bid) * f,
                 path[i].spread + (path[i + 1].spread - path[i].spread) * f, digits);
      }
   }

   // --- 4. Replace PLANTEST's prices with these ticks ------------------
   int written = CustomTicksReplace(NewSymbol, ticks[0].time_msc, ticks[count - 1].time_msc, ticks);
   if(written != count)
   {
      Progress(StringFormat("FAILED: wrote %d of %d ticks (error %d)", written, count, GetLastError()), false);
      return;
   }
   SymbolSelect(NewSymbol, true);

   // MT5 builds the 1-minute candles from the ticks. Wait until they are there.
   int bars = 0;
   for(int wait = 0; wait < 60; wait++)
   {
      bars = Bars(NewSymbol, PERIOD_M1);
      if(bars > 0)
         break;
      Sleep(500);
   }

   // --- 5. Report what was made ---------------------------------------
   Progress(StringFormat("%s: %d ticks from %s to %s, %d one-minute candles", NewSymbol, count,
                         TimeToString(ticks[0].time, TIME_DATE | TIME_SECONDS),
                         TimeToString(ticks[count - 1].time, TIME_DATE | TIME_SECONDS), bars), false);
   long fillingMode = SymbolInfoInteger(NewSymbol, SYMBOL_FILLING_MODE);
   Progress(StringFormat("Copied from %s: digits %d, contract size %.2f, lots %.2f to %.2f in steps of %.2f, stops level %d points, "
                         "filling rule flags %d, execution mode %d, profit currency %s",
                         CopyFrom, digits, SymbolInfoDouble(NewSymbol, SYMBOL_TRADE_CONTRACT_SIZE),
                         SymbolInfoDouble(NewSymbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(NewSymbol, SYMBOL_VOLUME_MAX),
                         SymbolInfoDouble(NewSymbol, SYMBOL_VOLUME_STEP), (int)SymbolInfoInteger(NewSymbol, SYMBOL_TRADE_STOPS_LEVEL),
                         (int)fillingMode, (int)SymbolInfoInteger(NewSymbol, SYMBOL_TRADE_EXEMODE),
                         SymbolInfoString(NewSymbol, SYMBOL_CURRENCY_PROFIT)), false);
   Progress("done", false);
}

//+------------------------------------------------------------------+
//| Reads the PATH lines into waypoints.                             |
//+------------------------------------------------------------------+
bool ReadPath(Waypoint &path[])
{
   ArrayResize(path, ArraySize(PATH));
   for(int i = 0; i < ArraySize(PATH); i++)
   {
      string field[];
      if(StringSplit(PATH[i], ',', field) != 3)
      {
         Progress("FAILED: this price path line is not 'date time, price, spread': " + PATH[i], false);
         return false;
      }
      path[i].time   = StringToTime(field[0]);
      path[i].bid    = StringToDouble(field[1]);
      path[i].spread = StringToDouble(field[2]);
      if(i > 0 && path[i].time <= path[i - 1].time)
      {
         Progress("FAILED: the price path must go forward in time: " + PATH[i], false);
         return false;
      }
   }
   return true;
}

//+------------------------------------------------------------------+
//| Adds quiet days: the price zigzags between 1996 and 2004 (a new  |
//| turn every 2 hours) and ends each day at 2000.                   |
//+------------------------------------------------------------------+
void AddQuietDays(Waypoint &path[], const datetime firstDay, const int days)
{
   for(int d = 0; d < days; d++)
   {
      datetime day = firstDay + d * 86400;
      for(int h = 0; h < 24; h += 2)
         AddWaypoint(path, day + h * 3600, (h == 0) ? 2000.0 : (((h / 2) % 2 == 1) ? 1996.0 : 2004.0));
      AddWaypoint(path, day + 86395, 2000.0);
   }
}

void AddWaypoint(Waypoint &path[], const datetime time, const double bid)
{
   int n = ArraySize(path);
   ArrayResize(path, n + 1);
   path[n].time   = time;
   path[n].bid    = bid;
   path[n].spread = 0.20;
}

//+------------------------------------------------------------------+
//| Adds one tick (a Bid and an Ask at one moment).                  |
//+------------------------------------------------------------------+
void AddTick(MqlTick &ticks[], int &count, const datetime time, const double bid, const double spread, const int digits)
{
   ArrayResize(ticks, count + 1, 200000);
   ZeroMemory(ticks[count]);
   ticks[count].time     = time;
   ticks[count].time_msc = (long)time * 1000;
   ticks[count].bid      = NormalizeDouble(bid, digits);
   ticks[count].ask      = NormalizeDouble(bid + spread, digits);
   ticks[count].flags    = TICK_FLAG_BID | TICK_FLAG_ASK;
   count++;
}

//+------------------------------------------------------------------+
//| Writes a line to the Experts log and to MQL5\Files\              |
//| plantest_progress.txt, so you can see what happened even when    |
//| MT5 was started from the command line.                           |
//+------------------------------------------------------------------+
void Progress(const string text, const bool fresh)
{
   Print("MakePlanTestSymbol: ", text);
   int flags  = FILE_TXT | FILE_ANSI | (fresh ? FILE_WRITE : FILE_READ | FILE_WRITE);
   int handle = FileOpen("plantest_progress.txt", flags);
   if(handle == INVALID_HANDLE)
      return;
   FileSeek(handle, 0, SEEK_END);
   FileWriteString(handle, text + "\r\n");
   FileClose(handle);
}
//+------------------------------------------------------------------+
