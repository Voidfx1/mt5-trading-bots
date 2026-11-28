# Get-IndexData.ps1
#
# Downloads daily prices for four stock indices from Yahoo Finance, from
# 1 January 2000 to today, and saves each one as a small text file (CSV)
# that the MT5 import scripts (ImportSPX.mq5, ImportIndices.mq5) can read.
#
#   S&P 500    (Yahoo ^GSPC)  -> spx_daily.csv   prices with 2 decimals
#   Nasdaq 100 (Yahoo ^NDX)   -> ndx_daily.csv   2 decimals
#   Dow Jones  (Yahoo ^DJI)   -> dji_daily.csv   1 decimal
#   DAX        (Yahoo ^GDAXI) -> dax_daily.csv   1 decimal
#
# Each line is one trading day:  date,open,high,low,close   e.g.
#   2000.01.03,1469.25,1478.00,1438.36,1455.22
#
# The price data itself is NOT kept in git: run this script again to get it.
# Yahoo's data is free and unofficial, and Yahoo can change or block this
# download at any time.
#
# How to run it (in PowerShell), putting the files where a separate MT5 copy
# looks for them:
#   .\Get-IndexData.ps1 -OutFolder "C:\path\to\separate MT5\MQL5\Files"
#
# -UseExisting converts files that were already downloaded (in the
# "yahoo_raw" folder) without downloading them again.

param(
  [string]$OutFolder = (Join-Path $PSScriptRoot "data"),
  [switch]$UseExisting
)

$indices = @(
  @{ Yahoo = '^GSPC';  Csv = 'spx_daily.csv'; Decimals = 2 },
  @{ Yahoo = '^NDX';   Csv = 'ndx_daily.csv'; Decimals = 2 },
  @{ Yahoo = '^DJI';   Csv = 'dji_daily.csv'; Decimals = 1 },
  @{ Yahoo = '^GDAXI'; Csv = 'dax_daily.csv'; Decimals = 1 }
)

$rawFolder = Join-Path $OutFolder "yahoo_raw"
New-Item -ItemType Directory -Force $OutFolder, $rawFolder | Out-Null

# Yahoo wants the dates as "seconds since 1 January 1970".
$from = 946684800   # 1 January 2000, 00:00 UTC
$to   = [long]((Get-Date).ToUniversalTime() - [datetime]'1970-01-01').TotalSeconds
# A plain browser-like name; Yahoo refuses requests that send none.
$headers = @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' }
# Always write numbers with a dot as the decimal sign, whatever the PC's language.
$dot = [Globalization.CultureInfo]::InvariantCulture

foreach ($ix in $indices) {
  $rawFile = Join-Path $rawFolder ("yahoo_" + $ix.Yahoo.TrimStart('^') + ".json")
  if (-not $UseExisting) {
    $url = "https://query1.finance.yahoo.com/v8/finance/chart/" + [uri]::EscapeDataString($ix.Yahoo) + "?period1=$from&period2=$to&interval=1d"
    try {
      Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $url -OutFile $rawFile -TimeoutSec 60
    } catch {
      Write-Warning "$($ix.Yahoo): download failed - $($_.Exception.Message)"
      continue
    }
  }
  if (-not (Test-Path $rawFile)) { Write-Warning "$($ix.Yahoo): no downloaded file at $rawFile"; continue }

  # Yahoo sends JSON: a list of times plus lists of open/high/low/close prices.
  $result = (Get-Content $rawFile -Raw | ConvertFrom-Json).chart.result[0]
  $q      = $result.indicators.quote[0]
  # Times are in UTC; adding the exchange's time difference gives the trading day's date.
  $offset = [int]$result.meta.gmtoffset
  $fmt    = "F" + $ix.Decimals
  $lines  = New-Object System.Collections.Generic.List[string]
  $lastDate = $null; $skipped = 0; $weekend = 0
  for ($i = 0; $i -lt $result.timestamp.Count; $i++) {
    $o = $q.open[$i]; $h = $q.high[$i]; $l = $q.low[$i]; $c = $q.close[$i]
    # Holidays sometimes come through as empty rows: leave them out.
    if ($null -eq $o -or $null -eq $h -or $null -eq $l -or $null -eq $c -or $c -le 0) { $skipped++; continue }
    $day = [DateTimeOffset]::FromUnixTimeSeconds([long]$result.timestamp[$i] + $offset).UtcDateTime.Date
    if ($day.DayOfWeek -in 'Saturday', 'Sunday') { $weekend++ }
    # Make sure the high and low really include the open and close.
    $h = [math]::Max($h, [math]::Max($o, $c))
    $l = [math]::Min($l, [math]::Min($o, $c))
    # Round to the index's number of decimals, then write it with exactly that many.
    $p = foreach ($v in $o, $h, $l, $c) { ([math]::Round($v, $ix.Decimals)).ToString($fmt, $dot) }
    $text = "{0},{1},{2},{3},{4}" -f $day.ToString('yyyy.MM.dd'), $p[0], $p[1], $p[2], $p[3]
    # If the same date appears twice, keep the later row.
    if ($lastDate -eq $day) { $lines.RemoveAt($lines.Count - 1) }
    $lines.Add($text); $lastDate = $day
  }
  $csv = Join-Path $OutFolder $ix.Csv
  $lines | Set-Content $csv -Encoding ASCII
  "{0}: {1} days, {2} to {3} -> {4} (empty rows left out: {5}, weekend dates: {6})" -f $ix.Yahoo, $lines.Count,
    ($lines[0] -split ',')[0], ($lines[$lines.Count - 1] -split ',')[0], $csv, $skipped, $weekend
}
