//+------------------------------------------------------------------+
//|                                              ReadExnessSpecs.mq5 |
//| Reads the trading conditions of Exness index symbols (contract   |
//| size, lot sizes, swap, currency) and measures their typical      |
//| spread from one week of real price ticks. Writes everything to   |
//| MQL5\Files\exness_specs.txt. It only READS - it never trades.    |
//+------------------------------------------------------------------+
#property version "1.00"

// Possible names for each index on Exness; the first one that exists is used.
string Candidates[] = { "US500m",
                        "USTECm", "US100m", "NAS100m",
                        "US30m", "DJ30m", "WS30m",
                        "DE30m", "DE40m", "GER40m", "GER30m",
                        "EURUSDm" };

int outFile = INVALID_HANDLE;

void Out(string text)
{
   Print(text);
   if(outFile != INVALID_HANDLE)
      FileWriteString(outFile, text + "\r\n");
}

// Sorts a copy of the spreads and returns the value at the given share (0.5 = median).
double Percentile(double &values[], double share)
{
   int n = ArraySize(values);
   if(n == 0)
      return 0;
   ArraySort(values);
   int i = (int)MathFloor(share * (n - 1));
   return values[i];
}

void MeasureSpread(string sym)
{
   // One normal trading week before Thanksgiving: Mon 16 Nov to Sat 21 Nov 2026 (server time).
   ulong fromMs = (ulong)D'2026.11.16 00:00' * 1000;
   ulong toMs   = (ulong)D'2026.11.21 00:00' * 1000;
   MqlTick ticks[];
   int got = -1;
   // The ticks have to be downloaded from the server first, so try for up to a minute.
   for(int attempt = 0; attempt < 60 && got <= 0; attempt++)
   {
      got = CopyTicksRange(sym, ticks, COPY_TICKS_INFO, fromMs, toMs);
      if(got <= 0)
         Sleep(1000);
   }
   if(got <= 0)
   {
      Out(StringFormat("  spread sample: no ticks received (error %d)", GetLastError()));
      return;
   }
   double point = SymbolInfoDouble(sym, SYMBOL_POINT);
   double all[], dayStart[];
   ArrayResize(all, got);
   int nStart = 0;
   for(int i = 0; i < got; i++)
   {
      all[i] = (ticks[i].ask - ticks[i].bid) / point;
      // Ticks in the first 30 minutes of each server day: when IndexDip would trade live.
      if((ticks[i].time % 86400) < 1800)
      {
         ArrayResize(dayStart, nStart + 1, 10000);
         dayStart[nStart++] = all[i];
      }
   }
   Out(StringFormat("  spread sample 16-20 Nov 2026: %d ticks | median %.0f points | 90%% of ticks at or below %.0f points",
                    got, Percentile(all, 0.5), Percentile(all, 0.9)));
   if(nStart > 0)
      Out(StringFormat("  first 30 min of each server day: %d ticks | median %.0f points", nStart, Percentile(dayStart, 0.5)));
   else
      Out("  first 30 min of each server day: no ticks (market closed then)");
}

void OnStart()
{
   outFile = FileOpen("exness_specs.txt", FILE_WRITE | FILE_TXT | FILE_ANSI);
   Out("Exness symbol conditions read on " + TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES) + " (server time)");
   for(int k = 0; k < ArraySize(Candidates); k++)
   {
      string sym = Candidates[k];
      bool isCustom = false;
      if(!SymbolExist(sym, isCustom) || isCustom)
         continue;
      SymbolSelect(sym, true);
      Sleep(500);
      MqlTick last;
      SymbolInfoTick(sym, last);
      Out("== " + sym + " - " + SymbolInfoString(sym, SYMBOL_DESCRIPTION));
      Out(StringFormat("  digits %d, point %g, contract size %g, profit currency %s, margin currency %s, calc mode %d",
                       (int)SymbolInfoInteger(sym, SYMBOL_DIGITS), SymbolInfoDouble(sym, SYMBOL_POINT),
                       SymbolInfoDouble(sym, SYMBOL_TRADE_CONTRACT_SIZE), SymbolInfoString(sym, SYMBOL_CURRENCY_PROFIT),
                       SymbolInfoString(sym, SYMBOL_CURRENCY_MARGIN), (int)SymbolInfoInteger(sym, SYMBOL_TRADE_CALC_MODE)));
      Out(StringFormat("  lots: min %g, step %g, max %g | tick size %g, tick value %g",
                       SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN), SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP),
                       SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX), SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE),
                       SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE)));
      Out(StringFormat("  swap mode %d, swap long %g, swap short %g, triple swap day %d | stops level %d",
                       (int)SymbolInfoInteger(sym, SYMBOL_SWAP_MODE), SymbolInfoDouble(sym, SYMBOL_SWAP_LONG),
                       SymbolInfoDouble(sym, SYMBOL_SWAP_SHORT), (int)SymbolInfoInteger(sym, SYMBOL_SWAP_ROLLOVER3DAYS),
                       (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL)));
      Out(StringFormat("  last price: bid %g, ask %g, current spread %d points",
                       last.bid, last.ask, (int)SymbolInfoInteger(sym, SYMBOL_SPREAD)));
      MeasureSpread(sym);
   }
   Out("done");
   FileClose(outFile);
}
//+------------------------------------------------------------------+
