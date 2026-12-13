//+------------------------------------------------------------------+
//|                                                NYOpen_EMA_CE.mq5 |
//|           NY Open Momentum (09:30 ET) + EMA 12 + Chandelier Exit |
//+------------------------------------------------------------------+
#property copyright "NYOpen_EMA_CE Quantitative Architecture"
#property version   "1.00"
#property description "EA berbasis momentum NY Open (09:30 ET M5), filter EMA, dan Wide Trailing Chandelier Exit."
#property strict

#include "Include/Types.mqh"
#include "Include/TimeNY.mqh"
#include "Include/Indicators.mqh"
#include "Include/RiskManager.mqh"
#include "Include/StatePersistence.mqh"
#include "Include/Notifier.mqh"
#include "Include/TradeExecutor.mqh"
#include "Include/DashboardGUI.mqh"

//+------------------------------------------------------------------+
//| 1. General & Execution                                           |
//+------------------------------------------------------------------+
input group "=== 1. General & Execution ==="
input ulong                InpMagicNumber          = 20260930;    // Magic Number unik EA
input string               InpTradeComment         = "NYOpen_EMA_CE"; // Komentar order
input ENUM_TIMEFRAMES      InpExecTimeframe        = PERIOD_M5;   // Timeframe eksekusi (terkunci M5 default)
input int                  InpMaxSpreadPoints      = 50;          // Maksimal spread (points), 0 = nonaktif
input int                  InpSlippagePoints       = 20;          // Toleransi slippage/deviation (points)
input bool                 InpTradeWeekends        = false;       // Izinkan entry Sabtu/Minggu (Crypto 24/7)

//+------------------------------------------------------------------+
//| 2. Time & DST Settings                                           |
//+------------------------------------------------------------------+
input group "=== 2. Time & DST Settings ==="
input ENUM_TIME_MODE       InpTimeMode             = TIME_AUTO_LIVE_MANUAL_TESTER; // Mode deteksi GMT offset
input int                  InpBrokerWinterGMTOffset= 2;           // GMT Offset broker saat Winter (jam)
input ENUM_DST_RULE        InpBrokerDSTRule        = DST_US;      // Aturan DST server broker
input int                  InpSessionHourNY        = 9;           // Jam target NY Open (ET)
input int                  InpSessionMinuteNY      = 30;          // Menit target NY Open (ET)
input int                  InpMaxSignalDelaySec    = 120;         // Toleransi delay close bar target (detik)

//+------------------------------------------------------------------+
//| 3. Strategy & Indicators                                         |
//+------------------------------------------------------------------+
input group "=== 3. Strategy & Indicators ==="
input int                  InpEMAPeriod            = 12;          // Periode EMA
input ENUM_APPLIED_PRICE   InpEMAAppliedPrice      = PRICE_CLOSE; // Harga acuan EMA
input int                  InpCEPeriod             = 22;          // Periode Lookback HH/LL & ATR Chandelier Exit
input double               InpCEMultiplier         = 8.0;         // Multiplier ATR Chandelier Exit
input ENUM_TRAIL_FREQ      InpTrailingFrequency    = TRAIL_ON_NEW_BAR; // Frekuensi update Trailing SL

//+------------------------------------------------------------------+
//| 4. Exit & Overlap Management                                     |
//+------------------------------------------------------------------+
input group "=== 4. Exit & Overlap Management ==="
input ENUM_EXIT_MODE       InpExitMode             = EXIT_TRAILING_CE; // Mode exit posisi
input double               InpFixedRR              = 2.0;         // Rasio Risk:Reward (untuk EXIT_FIXED_RR)
input double               InpHybridTP1_RR         = 1.5;         // Rasio TP1 (untuk EXIT_HYBRID)
input double               InpHybridClosePct       = 50.0;        // Persentase lot close di TP1 (untuk EXIT_HYBRID)
input bool                 InpHybridMoveBE         = false;       // Geser SL ke Breakeven setelah TP1 (jika CE < Entry)
input ENUM_OVERLAP_MODE    InpOverlapMode          = OVERLAP_IGNORE; // Aturan saat posisi lama masih terbuka
input int                  InpMaxOpenPositions     = 3;           // Maksimal layer searah (jika OVERLAP_PYRAMID)

//+------------------------------------------------------------------+
//| 5. Risk & Position Sizing                                        |
//+------------------------------------------------------------------+
input group "=== 5. Risk & Position Sizing ==="
input ENUM_RISK_BASE       InpRiskBase             = RISK_BALANCE; // Basis kalkulasi risk (%)
input double               InpRiskPercent          = 1.0;          // Persentase risiko per trade
input double               InpMinSLPoints          = 0.0;          // Jarak SL minimum (points), 0 = ikuti StopsLevel
input double               InpMaxSLPoints          = 0.0;          // Jarak SL maksimum (points), 0 = tanpa batas

//+------------------------------------------------------------------+
//| 6. Visuals, Dashboard & Notifications                            |
//+------------------------------------------------------------------+
input group "=== 6. Visuals, Dashboard & Notifications ==="
input bool                 InpShowDashboard        = true;        // Tampilkan panel kontrol on-chart
input bool                 InpDrawIndicators       = true;        // Gambar EMA & Chandelier Exit di chart
input int                  InpVisualLookbackBars   = 200;         // Jumlah bar historis untuk visualisasi CE
input bool                 InpPushNotifications    = false;       // Kirim notifikasi ke MT5 Mobile
input bool                 InpEnableTelegram       = false;       // Kirim notifikasi ke Telegram Bot Webhook
input string               InpTelegramBotToken     = "";          // Token Bot Telegram
input string               InpTelegramChatID       = "";          // Chat ID Telegram
input double               InpTelegramTrailMinR    = 0.25;        // Threshold minimal pergeseran SL (R) untuk notif

//+------------------------------------------------------------------+
//| 7. Strategy Tester Optimization                                  |
//+------------------------------------------------------------------+
input group "=== 7. Strategy Tester Optimization ==="
input ENUM_TESTER_METRIC   InpTesterMetric         = METRIC_PF_X_RF; // Metrik kustom OnTester()
input int                  InpMinTesterTrades      = 30;          // Minimal jumlah trade agar skor OnTester valid

//+------------------------------------------------------------------+
//| Variabel Global EA                                               |
//+------------------------------------------------------------------+
SRuntimeConfig    g_cfg;
CTimeNY           g_timeNY;
CIndicators       g_indicators;
CRiskManager      g_riskMgr;
CStatePersistence g_persistence;
CNotifier         g_notifier;
CTradeExecutor    g_executor;
CDashboardGUI     g_dashboard;
datetime          g_lastBarTime = 0;
bool              g_isPaused    = false;

//+------------------------------------------------------------------+
//| Menyimpan state posisi & status pause EA jika bukan Tester       |
//+------------------------------------------------------------------+
void SaveCurrentState(void)
  {
   SPositionState states[];
   g_executor.ExportStates(states);
   g_persistence.Save(states, g_isPaused);
  }

//+------------------------------------------------------------------+
//| Menyalin seluruh input ke struct SRuntimeConfig                  |
//+------------------------------------------------------------------+
void BuildRuntimeConfig(SRuntimeConfig &cfg)
  {
   cfg.magicNumber           = InpMagicNumber;
   cfg.tradeComment          = InpTradeComment;
   cfg.execTimeframe         = InpExecTimeframe;
   cfg.maxSpreadPoints       = InpMaxSpreadPoints;
   cfg.slippagePoints        = InpSlippagePoints;
   cfg.tradeWeekends         = InpTradeWeekends;

   cfg.timeMode              = InpTimeMode;
   cfg.brokerWinterGMTOffset = InpBrokerWinterGMTOffset;
   cfg.brokerDSTRule         = InpBrokerDSTRule;
   cfg.sessionHourNY         = InpSessionHourNY;
   cfg.sessionMinuteNY       = InpSessionMinuteNY;
   cfg.maxSignalDelaySec     = InpMaxSignalDelaySec;

   cfg.emaPeriod             = InpEMAPeriod;
   cfg.emaAppliedPrice       = InpEMAAppliedPrice;
   cfg.cePeriod              = InpCEPeriod;
   cfg.ceMultiplier          = InpCEMultiplier;
   cfg.trailingFrequency     = InpTrailingFrequency;

   cfg.exitMode              = InpExitMode;
   cfg.fixedRR               = InpFixedRR;
   cfg.hybridTP1_RR          = InpHybridTP1_RR;
   cfg.hybridClosePct        = InpHybridClosePct;
   cfg.hybridMoveBE          = InpHybridMoveBE;
   cfg.overlapMode           = InpOverlapMode;
   cfg.maxOpenPositions      = InpMaxOpenPositions;

   cfg.riskBase              = InpRiskBase;
   cfg.riskPercent           = InpRiskPercent;
   cfg.minSLPoints           = InpMinSLPoints;
   cfg.maxSLPoints           = InpMaxSLPoints;

   cfg.showDashboard         = InpShowDashboard;
   cfg.drawIndicators        = InpDrawIndicators;
   cfg.visualLookbackBars    = InpVisualLookbackBars;
   cfg.pushNotifications     = InpPushNotifications;
   cfg.enableTelegram        = InpEnableTelegram;
   cfg.telegramBotToken      = InpTelegramBotToken;
   cfg.telegramChatID        = InpTelegramChatID;
   cfg.telegramTrailMinR     = InpTelegramTrailMinR;

   cfg.testerMetric          = InpTesterMetric;
   cfg.minTesterTrades       = InpMinTesterTrades;
  }

//+------------------------------------------------------------------+
//| Validasi Parameter Input Dasar                                   |
//+------------------------------------------------------------------+
bool ValidateParameters(string &outError)
  {
   if(InpBrokerWinterGMTOffset < -12 || InpBrokerWinterGMTOffset > 14)
     {
      outError = "InpBrokerWinterGMTOffset harus di antara -12 dan +14";
      return false;
     }
   if(InpSessionHourNY < 0 || InpSessionHourNY > 23 || InpSessionMinuteNY < 0 || InpSessionMinuteNY > 59)
     {
      outError = "Jam/menit sesi NY tidak valid";
      return false;
     }
   if(InpEMAPeriod < 1 || InpCEPeriod < 1 || InpCEMultiplier <= 0.0)
     {
      outError = "Parameter indikator EMA/CE harus lebih besar dari 0";
      return false;
     }
   if(InpRiskPercent <= 0.0 || InpRiskPercent > 100.0)
     {
      outError = "InpRiskPercent harus di antara 0.01 dan 100.0";
      return false;
     }
   if(InpMaxOpenPositions < 1)
     {
      outError = "InpMaxOpenPositions minimal 1";
      return false;
     }
   if(InpExitMode == EXIT_FIXED_RR && InpFixedRR <= 0.0)
     {
      outError = "InpFixedRR harus > 0 pada mode EXIT_FIXED_RR";
      return false;
     }
   if(InpExitMode == EXIT_HYBRID && (InpHybridTP1_RR <= 0.0 || InpHybridClosePct <= 0.0 || InpHybridClosePct >= 100.0))
     {
      outError = "Parameter EXIT_HYBRID tidak valid (TP1_RR > 0 dan 0 < ClosePct < 100)";
      return false;
     }
   if(InpMinSLPoints > 0.0 && InpMaxSLPoints > 0.0 && InpMinSLPoints > InpMaxSLPoints)
     {
      outError = "InpMinSLPoints tidak boleh lebih besar dari InpMaxSLPoints";
      return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   string errMsg = "";
   if(!ValidateParameters(errMsg))
     {
      PrintFormat("[INIT ERROR] %s", errMsg);
      return(INIT_PARAMETERS_INCORRECT);
     }

   BuildRuntimeConfig(g_cfg);
   g_timeNY.Init(g_cfg);
   g_timeNY.RefreshLiveOffset();

   if(!g_indicators.Init(_Symbol, g_cfg))
     {
      Print("[INIT ERROR] Gagal menginisialisasi modul Indicators.");
      return(INIT_FAILED);
     }

   g_riskMgr.Init(_Symbol, g_cfg);
   g_notifier.Init(_Symbol, g_cfg);
   g_persistence.Init(_Symbol, g_cfg.magicNumber);
   g_executor.Init(_Symbol, g_cfg);
   g_executor.AttachServices(GetPointer(g_notifier), GetPointer(g_persistence));

   // Pulihkan state dari file lokal (crash recovery saat restart VPS/MT5)
   SPositionState loadedStates[];
   bool loadedPaused = false;
   if(g_persistence.Load(loadedStates, loadedPaused))
     {
      g_isPaused = loadedPaused;
      g_executor.LoadStates(loadedStates);
     }
   else
     {
      g_isPaused = false;
      g_executor.SyncStatesWithOpenPositions();
     }

   if(g_executor.ConsumeStateDirty())
      SaveCurrentState();

   g_lastBarTime = iTime(_Symbol, g_cfg.execTimeframe, 0);

   // Inisialisasi Dashboard & visualisasi EMA/CE (otomatis nonaktif saat optimasi/non-visual)
   g_dashboard.Init(_Symbol, g_cfg, g_indicators);
   g_dashboard.DrawChandelierVisual(g_indicators);
   g_dashboard.Update(g_timeNY, g_indicators, g_executor, g_isPaused, true);

   if(!MQLInfoInteger(MQL_TESTER))
      EventSetTimer(1);

   // Jalankan self-test DST hanya saat bukan Genetic Optimization agar eksekusi cepat
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
     {
      if(!g_timeNY.RunSelfTest())
         Print("[INIT WARNING] Sebagian self-test TimeNY gagal, periksa log di atas.");

      PrintFormat("[INIT READY v1.0] %s | TF=%s | Magic=%I64u | Mode=%s | Filling=%s | Recovered=%d | Status=%s | %s",
                  _Symbol,
                  EnumToString(g_cfg.execTimeframe),
                  g_cfg.magicNumber,
                  (g_executor.IsNetting() ? "Netting" : "Hedging"),
                  EnumToString(g_executor.GetFillingMode()),
                  g_executor.GetActiveStateCount(),
                  (g_isPaused ? "PAUSED" : "ACTIVE"),
                  g_timeNY.FormatTimeDebug(TimeCurrent()));
     }

   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   g_dashboard.Deinit();
   SaveCurrentState();
   g_indicators.Deinit();

   if(!MQLInfoInteger(MQL_OPTIMIZATION))
      PrintFormat("[DEINIT] NYOpen_EMA_CE berhenti (reason=%d)", reason);
  }

//+------------------------------------------------------------------+
//| Timer function (update jam & countdown konfirmasi GUI per detik) |
//+------------------------------------------------------------------+
void OnTimer()
  {
   g_timeNY.RefreshLiveOffset();
   g_dashboard.Update(g_timeNY, g_indicators, g_executor, g_isPaused);
  }

//+------------------------------------------------------------------+
//| ChartEvent function (menangani tombol Pause & Emergency Close)   |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
  {
   ENUM_GUI_ACTION action = g_dashboard.OnChartEvent(id, lparam, dparam, sparam);

   if(action == GUI_ACTION_TOGGLE_PAUSE)
     {
      g_isPaused = !g_isPaused;
      SaveCurrentState();
      PrintFormat("[GUI] Status EA diubah menjadi: %s", (g_isPaused ? "PAUSED" : "ACTIVE"));
      g_dashboard.Update(g_timeNY, g_indicators, g_executor, g_isPaused, true);
     }
   else if(action == GUI_ACTION_CLOSE_ALL)
     {
      bool ok = g_executor.CloseAllPositions("Emergency Close All (GUI)");
      g_isPaused = true; // Q12: Auto-pause setelah Emergency Close All
      SaveCurrentState();
      string msg = StringFormat("EMERGENCY CLOSE ALL dieksekusi via Dashboard (sukses=%s). EA kini PAUSED.",
                                (ok ? "YA" : "SEBAGIAN"));
      Print("[GUI] ", msg);
      g_notifier.NotifyError(msg);
      g_dashboard.Update(g_timeNY, g_indicators, g_executor, g_isPaused, true);
     }
   else if(id == CHARTEVENT_OBJECT_CLICK)
     {
      // Segarkan tampilan saat klik pertama pada tombol CLOSE ALL (masuk mode CONFIRM?)
      g_dashboard.Update(g_timeNY, g_indicators, g_executor, g_isPaused, true);
     }
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   // Segarkan cache offset server jika berjalan di Live/Demo mode Auto
   g_timeNY.RefreshLiveOffset();

   // Deteksi pembentukan bar baru pada timeframe eksekusi (default M5)
   datetime currentBar0 = iTime(_Symbol, g_cfg.execTimeframe, 0);
   bool isNewBar = (currentBar0 > 0 && currentBar0 != g_lastBarTime);
   if(isNewBar)
      g_lastBarTime = currentBar0;

   // Kelola posisi aktif (tetap jalan meski EA PAUSED agar SL trailing tetap aman)
   g_executor.ManageOpenPositions(g_indicators, g_riskMgr, isNewBar);

   if(isNewBar && !g_isPaused)
     {
      // Ambil bar yang baru saja close (shift = 1) untuk menghindari look-ahead bias
      datetime bar1Time = iTime(_Symbol, g_cfg.execTimeframe, 1);
      int barDurationSec = PeriodSeconds(g_cfg.execTimeframe);
      string rejectReason = "";

      if(g_timeNY.IsTargetSessionBar(bar1Time, TimeCurrent(), barDurationSec, rejectReason))
        {
         SSignalInfo sig;
         datetime bar1TimeNY = g_timeNY.ServerToNY(bar1Time);
         bool hasSignal = g_indicators.EvaluateEntrySignal(bar1Time, bar1TimeNY, sig);

         if(hasSignal)
           {
            string execLog = "";
            bool executed = g_executor.ProcessEntrySignal(sig, g_riskMgr, execLog);
            if(!MQLInfoInteger(MQL_OPTIMIZATION))
               PrintFormat("[%s] %s", (executed ? "EXEC" : "SKIP"), execLog);
           }
         else if(!MQLInfoInteger(MQL_OPTIMIZATION))
           {
            PrintFormat("[SIGNAL SKIP] NY=%s | Reason=%s",
                        TimeToString(bar1TimeNY, TIME_DATE | TIME_MINUTES),
                        sig.rejectReason);
           }
        }
     }

   if(isNewBar)
      g_dashboard.DrawChandelierVisual(g_indicators);

   if(g_executor.ConsumeStateDirty())
      SaveCurrentState();

   g_dashboard.Update(g_timeNY, g_indicators, g_executor, g_isPaused);
  }

//+------------------------------------------------------------------+
//| Tester function (metrik optimasi dengan proteksi minimum trade)  |
//+------------------------------------------------------------------+
double OnTester()
  {
   double totalTrades = TesterStatistics(STAT_TRADES);
   if(totalTrades < (double)g_cfg.minTesterTrades)
      return(0.0);

   double netProfit = TesterStatistics(STAT_PROFIT);
   if(netProfit <= 0.0)
      return(0.0);

   double pf = MathMin(TesterStatistics(STAT_PROFIT_FACTOR), 10.0);
   double rf = TesterStatistics(STAT_RECOVERY_FACTOR);

   switch(g_cfg.testerMetric)
     {
      case METRIC_PF_X_RF:
         return (pf > 0.0 && rf > 0.0) ? (pf * rf) : 0.0;

      case METRIC_RECOVERY_FACTOR:
         return (rf > 0.0) ? rf : 0.0;

      case METRIC_EXPECTANCY_R:
        {
         double lossTrades = MathMax(1.0, TesterStatistics(STAT_LOSS_TRADES));
         double avgLoss    = MathAbs(TesterStatistics(STAT_GROSS_LOSS)) / lossTrades;
         double payoff     = TesterStatistics(STAT_EXPECTED_PAYOFF);
         if(avgLoss > 0.0)
            return (payoff / avgLoss);
         return MathMin(10.0, rf);
        }

      default:
         return(0.0);
     }
  }
//+------------------------------------------------------------------+
