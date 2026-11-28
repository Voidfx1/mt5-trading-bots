//+------------------------------------------------------------------+
//|                                               ImportSPX_S100.mq5 |
//| Same as ImportSPX, but makes the STRESS-TEST copy of the S&P 500 |
//| symbol with double the spread (1.00 index point instead of 0.50).|
//| It also writes each step to MQL5\Files\import_progress.txt, so   |
//| if it ever gets stuck we can see exactly where.                  |
//+------------------------------------------------------------------+
#property version "1.00"

input string CsvFile               = "spx_daily.csv";     // In MQL5\Files: date,open,high,low,close
input string NewSymbol             = "SPX500_Yahoo_S100"; // Name of the custom symbol (stress test)
input int    SpreadPoints          = 100;                 // Fixed spread in points (100 = 1.00 index point)
input double SwapLongAnnualPercent = -7.40;               // Overnight swap on BUY trades, % per year of the price

// Adds one line to the progress file and closes it straight away,
// so the line is saved on disk even if the next step hangs.
void Step(string text)
{
   int h = FileOpen("import_progress.txt", FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h != INVALID_HANDLE)
   {
      FileSeek(h, 0, SEEK_END);
      FileWriteString(h, TimeToString(TimeLocal(), TIME_SECONDS) + " " + text + "\r\n");
      FileClose(h);
   }
   Print("IMPORT step: ", text);
}

void OnStart()
{
   Step("started");
   // Start clean if the symbol already exists.
   bool exists = SymbolInfoInteger(NewSymbol, SYMBOL_CUSTOM) != 0;
   Step("checked whether it exists: " + (exists ? "yes" : "no"));
   if(exists)
   {
      SymbolSelect(NewSymbol, false);
      if(!CustomSymbolDelete(NewSymbol))
         PrintFormat("IMPORT: could not delete the old %s (error %d)", NewSymbol, GetLastError());
   }
   if(!CustomSymbolCreate(NewSymbol, "Custom\\SP500"))
   {
      Step("could not create, error " + (string)GetLastError());
      return;
   }
   Step("created");

   // Trading conditions copied from Exness US500m (read from the Exness server):
   // 2 digits, contract size 1, lots 0.14 to 1000 in steps of 0.01, USD, no commission.
   bool ok = true;
   ok &= CustomSymbolSetString(NewSymbol, SYMBOL_DESCRIPTION, "S&P 500 daily (Yahoo ^GSPC) with Exness US500m conditions, DOUBLE spread");
   ok &= CustomSymbolSetString(NewSymbol, SYMBOL_CURRENCY_BASE, "USD");
   ok &= CustomSymbolSetString(NewSymbol, SYMBOL_CURRENCY_PROFIT, "USD");
   ok &= CustomSymbolSetString(NewSymbol, SYMBOL_CURRENCY_MARGIN, "USD");
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_DIGITS, 2);
   ok &= CustomSymbolSetDouble(NewSymbol, SYMBOL_POINT, 0.01);
   ok &= CustomSymbolSetDouble(NewSymbol, SYMBOL_TRADE_TICK_SIZE, 0.01);
   ok &= CustomSymbolSetDouble(NewSymbol, SYMBOL_TRADE_TICK_VALUE, 0.01);
   ok &= CustomSymbolSetDouble(NewSymbol, SYMBOL_TRADE_CONTRACT_SIZE, 1.0);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_TRADE_CALC_MODE, SYMBOL_CALC_MODE_CFDLEVERAGE);
   // The lot step must be set before the minimum lot (the minimum has to fit the step).
   if(!CustomSymbolSetDouble(NewSymbol, SYMBOL_VOLUME_STEP, 0.01)) { ok = false; PrintFormat("IMPORT: volume step failed (%d)", GetLastError()); }
   if(!CustomSymbolSetDouble(NewSymbol, SYMBOL_VOLUME_MAX, 1000.0)) { ok = false; PrintFormat("IMPORT: volume max failed (%d)", GetLastError()); }
   if(!CustomSymbolSetDouble(NewSymbol, SYMBOL_VOLUME_MIN, 0.14))   { ok = false; PrintFormat("IMPORT: volume min failed (%d)", GetLastError()); }
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_TRADE_MODE, SYMBOL_TRADE_MODE_FULL);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_TRADE_EXEMODE, SYMBOL_TRADE_EXECUTION_MARKET);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_FILLING_MODE, SYMBOL_FILLING_FOK | SYMBOL_FILLING_IOC);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_TRADE_STOPS_LEVEL, 0);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_TRADE_FREEZE_LEVEL, 0);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_CHART_MODE, SYMBOL_CHART_MODE_BID);
   // Costs: fixed spread, overnight swap as a yearly % of the price, triple swap on Friday.
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_SPREAD_FLOAT, false);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_SPREAD, SpreadPoints);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_SWAP_MODE, SYMBOL_SWAP_MODE_INTEREST_CURRENT);
   ok &= CustomSymbolSetDouble(NewSymbol, SYMBOL_SWAP_LONG, SwapLongAnnualPercent);
   ok &= CustomSymbolSetDouble(NewSymbol, SYMBOL_SWAP_SHORT, 0.0);
   ok &= CustomSymbolSetInteger(NewSymbol, SYMBOL_SWAP_ROLLOVER3DAYS, FRIDAY);
   // Open all day Monday to Friday, so orders at the 00:00 bar are accepted.
   for(int day = MONDAY; day <= FRIDAY; day++)
   {
      ok &= CustomSymbolSetSessionQuote(NewSymbol, (ENUM_DAY_OF_WEEK)day, 0, 0, 86400);
      ok &= CustomSymbolSetSessionTrade(NewSymbol, (ENUM_DAY_OF_WEEK)day, 0, 0, 86400);
   }
   Step("properties set, all ok: " + (ok ? "yes" : "no, last error " + (string)GetLastError()));

   // Read the daily prices.
   int file = FileOpen(CsvFile, FILE_READ | FILE_CSV | FILE_ANSI, ',');
   if(file == INVALID_HANDLE)
   {
      Step("could not open the CSV, error " + (string)GetLastError());
      return;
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
      rates[count].open        = NormalizeDouble(o, 2);
      rates[count].high        = NormalizeDouble(h, 2);
      rates[count].low         = NormalizeDouble(l, 2);
      rates[count].close       = NormalizeDouble(c, 2);
      rates[count].tick_volume = 4;
      rates[count].spread      = SpreadPoints;
      rates[count].real_volume = 0;
      count++;
   }
   FileClose(file);
   Step("CSV read, " + (string)count + " days");

   int written = CustomRatesReplace(NewSymbol, rates[0].time, rates[count - 1].time + 60, rates);
   Step("prices written: " + (string)written);
   SymbolSelect(NewSymbol, true);
   PrintFormat("IMPORT: %s created, %d daily bars read, %d written, %s to %s",
               NewSymbol, count, written, TimeToString(rates[0].time, TIME_DATE), TimeToString(rates[count - 1].time, TIME_DATE));
   PrintFormat("IMPORT: check - digits %d, contract %.2f, min lot %.2f, step %.2f, spread %d (float %d), swap mode %d, swap long %.2f, tick value %.4f, calc mode %d",
               (int)SymbolInfoInteger(NewSymbol, SYMBOL_DIGITS), SymbolInfoDouble(NewSymbol, SYMBOL_TRADE_CONTRACT_SIZE),
               SymbolInfoDouble(NewSymbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(NewSymbol, SYMBOL_VOLUME_STEP),
               (int)SymbolInfoInteger(NewSymbol, SYMBOL_SPREAD), (int)SymbolInfoInteger(NewSymbol, SYMBOL_SPREAD_FLOAT),
               (int)SymbolInfoInteger(NewSymbol, SYMBOL_SWAP_MODE), SymbolInfoDouble(NewSymbol, SYMBOL_SWAP_LONG),
               SymbolInfoDouble(NewSymbol, SYMBOL_TRADE_TICK_VALUE), (int)SymbolInfoInteger(NewSymbol, SYMBOL_TRADE_CALC_MODE));
   Step("finished");
}
//+------------------------------------------------------------------+
