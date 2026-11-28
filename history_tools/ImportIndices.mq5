//+------------------------------------------------------------------+
//|                                                ImportIndices.mq5 |
//| Creates three custom symbols with daily prices from Yahoo        |
//| (Nasdaq 100, Dow Jones, DAX) and the trading conditions of the   |
//| matching Exness symbols, for backtesting IndexDip on history     |
//| older than Exness has. Same method as ImportSPX.                 |
//| Each step is written to MQL5\Files\import_progress.txt.          |
//+------------------------------------------------------------------+
// Each day becomes one 1-minute bar at 00:00 holding that day's open,
// high, low and close. "1 minute OHLC" then walks open -> high/low ->
// close once per day, so stop losses are checked against the day's range.
#property version "1.00"

// One row per index. All values were read from the Exness server on 27 Nov 2026:
// contract size, digits and lot sizes as on Exness; spread = median of one week of
// real ticks (16-20 Nov 2026); swap = Exness's buy swap per lot per night turned into
// a yearly % of the price (points x point x contract x 360 / price that day).
struct IndexSetup
{
   string name;          // custom symbol name
   string csv;           // file in MQL5\Files
   string description;
   int    digits;
   double contract;      // money per 1 point move for 1 lot, in USD
   double minLot;
   double maxLot;
   int    spreadPoints;
   double swapLongPct;   // yearly %, negative = we pay
};

int progress = INVALID_HANDLE;

void Step(string text)
{
   int h = FileOpen("import_progress.txt", FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h != INVALID_HANDLE)
   {
      FileSeek(h, 0, SEEK_END);
      FileWriteString(h, TimeToString(TimeLocal(), TIME_SECONDS) + " " + text + "\r\n");
      FileClose(h);
   }
   Print("IMPORT: ", text);
}

bool ImportOne(const IndexSetup &s)
{
   string sym = s.name;
   if(SymbolInfoInteger(sym, SYMBOL_CUSTOM))
   {
      SymbolSelect(sym, false);
      if(!CustomSymbolDelete(sym))
         Step(sym + ": could not delete the old copy, error " + (string)GetLastError());
   }
   if(!CustomSymbolCreate(sym, "Custom\\Indices"))
   {
      Step(sym + ": could not create, error " + (string)GetLastError());
      return false;
   }
   double point = MathPow(10, -s.digits);
   bool ok = true;
   ok &= CustomSymbolSetString(sym, SYMBOL_DESCRIPTION, s.description);
   ok &= CustomSymbolSetString(sym, SYMBOL_CURRENCY_BASE, "USD");
   ok &= CustomSymbolSetString(sym, SYMBOL_CURRENCY_PROFIT, "USD");
   ok &= CustomSymbolSetString(sym, SYMBOL_CURRENCY_MARGIN, "USD");
   ok &= CustomSymbolSetInteger(sym, SYMBOL_DIGITS, s.digits);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_POINT, point);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_TRADE_TICK_SIZE, point);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_TRADE_TICK_VALUE, point * s.contract);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_TRADE_CONTRACT_SIZE, s.contract);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_TRADE_CALC_MODE, SYMBOL_CALC_MODE_CFDLEVERAGE);
   // The lot step must be set before the minimum lot (the minimum has to fit the step).
   ok &= CustomSymbolSetDouble(sym, SYMBOL_VOLUME_STEP, 0.01);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_VOLUME_MAX, s.maxLot);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_VOLUME_MIN, s.minLot);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_TRADE_MODE, SYMBOL_TRADE_MODE_FULL);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_TRADE_EXEMODE, SYMBOL_TRADE_EXECUTION_MARKET);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_FILLING_MODE, SYMBOL_FILLING_FOK | SYMBOL_FILLING_IOC);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_TRADE_STOPS_LEVEL, 0);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL, 0);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_CHART_MODE, SYMBOL_CHART_MODE_BID);
   // Costs: fixed spread, overnight swap as a yearly % of the price, triple swap on Friday (as on Exness).
   ok &= CustomSymbolSetInteger(sym, SYMBOL_SPREAD_FLOAT, false);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_SPREAD, s.spreadPoints);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_SWAP_MODE, SYMBOL_SWAP_MODE_INTEREST_CURRENT);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_SWAP_LONG, s.swapLongPct);
   ok &= CustomSymbolSetDouble(sym, SYMBOL_SWAP_SHORT, 0.0);
   ok &= CustomSymbolSetInteger(sym, SYMBOL_SWAP_ROLLOVER3DAYS, FRIDAY);
   // Open all day Monday to Friday, so orders at the 00:00 bar are accepted.
   for(int day = MONDAY; day <= FRIDAY; day++)
   {
      ok &= CustomSymbolSetSessionQuote(sym, (ENUM_DAY_OF_WEEK)day, 0, 0, 86400);
      ok &= CustomSymbolSetSessionTrade(sym, (ENUM_DAY_OF_WEEK)day, 0, 0, 86400);
   }
   if(!ok)
      Step(sym + ": warning - a property could not be set (last error " + (string)GetLastError() + ")");

   int file = FileOpen(s.csv, FILE_READ | FILE_CSV | FILE_ANSI, ',');
   if(file == INVALID_HANDLE)
   {
      Step(sym + ": could not open " + s.csv + ", error " + (string)GetLastError());
      return false;
   }
   MqlRates rates[];
   int count = 0;
   while(!FileIsEnding(file))
   {
      string dateText = FileReadString(file);
      if(dateText == "")
         break;
      double o = StringToDouble(FileReadString(file));
      double h = StringToDouble(FileReadString(file));
      double l = StringToDouble(FileReadString(file));
      double c = StringToDouble(FileReadString(file));
      ArrayResize(rates, count + 1, 8000);
      rates[count].time        = StringToTime(dateText);   // that day, 00:00
      rates[count].open        = NormalizeDouble(o, s.digits);
      rates[count].high        = NormalizeDouble(h, s.digits);
      rates[count].low         = NormalizeDouble(l, s.digits);
      rates[count].close       = NormalizeDouble(c, s.digits);
      rates[count].tick_volume = 4;
      rates[count].spread      = s.spreadPoints;
      rates[count].real_volume = 0;
      count++;
   }
   FileClose(file);
   int written = CustomRatesReplace(sym, rates[0].time, rates[count - 1].time + 60, rates);
   SymbolSelect(sym, true);
   Step(StringFormat("%s: %d days read, %d written, %s to %s | digits %d, contract %.4f, lots %.2f-%.0f step %.2f, spread %d (float %d), swap mode %d, swap long %.2f%%, tick value %.5f",
                     sym, count, written, TimeToString(rates[0].time, TIME_DATE), TimeToString(rates[count - 1].time, TIME_DATE),
                     (int)SymbolInfoInteger(sym, SYMBOL_DIGITS), SymbolInfoDouble(sym, SYMBOL_TRADE_CONTRACT_SIZE),
                     SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN), SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX), SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP),
                     (int)SymbolInfoInteger(sym, SYMBOL_SPREAD), (int)SymbolInfoInteger(sym, SYMBOL_SPREAD_FLOAT),
                     (int)SymbolInfoInteger(sym, SYMBOL_SWAP_MODE), SymbolInfoDouble(sym, SYMBOL_SWAP_LONG),
                     SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE)));
   return written == count;
}

void OnStart()
{
   Step("started");
   IndexSetup list[3];
   // Nasdaq 100 = Exness USTECm: 2 digits, 1 USD per point, lots 0.05-500,
   // spread 112 points (1.12), swap -561.7 points = 5.617 USD a night at 26,697.8 -> -7.57% a year.
   list[0].name = "NDX100_Yahoo"; list[0].csv = "ndx_daily.csv"; list[0].description = "Nasdaq 100 daily (Yahoo ^NDX), Exness USTECm conditions";
   list[0].digits = 2; list[0].contract = 1.0; list[0].minLot = 0.05; list[0].maxLot = 500; list[0].spreadPoints = 112; list[0].swapLongPct = -7.57;
   // Dow Jones = Exness US30m: 1 digit, 1 USD per point, lots 0.05-500,
   // spread 10 points (1.0), swap -100.8 points = 10.08 USD a night at 50,927.3 -> -7.13% a year.
   list[1].name = "DJ30_Yahoo"; list[1].csv = "dji_daily.csv"; list[1].description = "Dow Jones daily (Yahoo ^DJI), Exness US30m conditions";
   list[1].digits = 1; list[1].contract = 1.0; list[1].minLot = 0.05; list[1].maxLot = 500; list[1].spreadPoints = 10; list[1].swapLongPct = -7.13;
   // DAX = Exness DE30m: 1 digit, 1 EUR per point, lots 0.07-300,
   // spread 7 points (0.7), swap -54.5 points = 5.45 EUR a night at 25,417.4 -> -7.72% a year.
   // The test account is in USD, so 1 EUR per point is turned into 1.0956 USD per point
   // (EURUSDm on 27 Nov 2026). With 1% risk sizing this hardly changes the result in %.
   list[2].name = "DAX40_Yahoo"; list[2].csv = "dax_daily.csv"; list[2].description = "DAX daily (Yahoo ^GDAXI), Exness DE30m conditions";
   list[2].digits = 1; list[2].contract = 1.0956; list[2].minLot = 0.07; list[2].maxLot = 300; list[2].spreadPoints = 7; list[2].swapLongPct = -7.72;

   for(int i = 0; i < 3; i++)
      ImportOne(list[i]);
   Step("finished");
}
//+------------------------------------------------------------------+
