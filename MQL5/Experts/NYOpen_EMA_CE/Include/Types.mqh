//+------------------------------------------------------------------+
//|                                                        Types.mqh |
//|                    Definisi Tipe, Enum, dan Struct Konfigurasi EA |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_TYPES_MQH__
#define __NYOPEN_EMA_CE_TYPES_MQH__

//+------------------------------------------------------------------+
//| Enum Pengaturan Konversi Waktu & DST                             |
//+------------------------------------------------------------------+
enum ENUM_TIME_MODE
  {
   TIME_AUTO_LIVE_MANUAL_TESTER = 0, // Auto-detect saat Live, Manual + DST saat Tester
   TIME_MANUAL_ONLY             = 1  // Selalu pakai offset & aturan DST manual
  };

enum ENUM_DST_RULE
  {
   DST_US   = 0, // Aturan DST Amerika Serikat (Minggu ke-2 Mar - Minggu ke-1 Nov)
   DST_EU   = 1, // Aturan DST Eropa (Minggu terakhir Mar - Minggu terakhir Okt)
   DST_NONE = 2  // Tanpa DST (GMT Offset tetap sepanjang tahun)
  };

//+------------------------------------------------------------------+
//| Enum Frekuensi Trailing, Mode Exit, Overlap, Risk & Tester       |
//+------------------------------------------------------------------+
enum ENUM_TRAIL_FREQ
  {
   TRAIL_ON_NEW_BAR = 0, // Update Trailing SL saat bar M5 baru terbentuk
   TRAIL_ON_TICK    = 1  // Update Trailing SL setiap tick (High[0]/Low[0] + ATR[1])
  };

enum ENUM_EXIT_MODE
  {
   EXIT_TRAILING_CE = 0, // Pure Trailing Chandelier Exit
   EXIT_FIXED_RR    = 1, // SL di CE aktif + TP tetap berdasarkan rasio R:R
   EXIT_HYBRID      = 2  // Partial close di TP1 + sisa posisi trailing dengan CE
  };

enum ENUM_OVERLAP_MODE
  {
   OVERLAP_IGNORE        = 0, // Abaikan sinyal baru jika posisi masih terbuka
   OVERLAP_CLOSE_REVERSE = 1, // Tutup posisi lama jika berlawanan arah, lalu entry baru
   OVERLAP_PYRAMID       = 2  // Tambah posisi searah hingga MaxOpenPositions
  };

enum ENUM_RISK_BASE
  {
   RISK_BALANCE = 0, // Persentase risiko dihitung dari Account Balance
   RISK_EQUITY  = 1  // Persentase risiko dihitung dari Account Equity
  };

enum ENUM_TESTER_METRIC
  {
   METRIC_PF_X_RF        = 0, // Profit Factor (capped) x Recovery Factor
   METRIC_EXPECTANCY_R   = 1, // Rata-rata R-Multiple per trade
   METRIC_RECOVERY_FACTOR= 2  // Recovery Factor murni
  };

enum ENUM_SIGNAL_DIR
  {
   SIGNAL_NONE =  0,
   SIGNAL_BUY  =  1,
   SIGNAL_SELL = -1
  };

enum ENUM_GUI_ACTION
  {
   GUI_ACTION_NONE         = 0,
   GUI_ACTION_TOGGLE_PAUSE = 1,
   GUI_ACTION_CLOSE_ALL    = 2
  };

//+------------------------------------------------------------------+
//| Struct Konfigurasi Runtime (salinan input parameters)             |
//+------------------------------------------------------------------+
struct SRuntimeConfig
  {
   // 1. General & Execution
   ulong              magicNumber;
   string             tradeComment;
   ENUM_TIMEFRAMES    execTimeframe;
   int                maxSpreadPoints;
   int                slippagePoints;
   bool               tradeWeekends;

   // 2. Time & DST Settings
   ENUM_TIME_MODE     timeMode;
   int                brokerWinterGMTOffset;
   ENUM_DST_RULE      brokerDSTRule;
   int                sessionHourNY;
   int                sessionMinuteNY;
   int                maxSignalDelaySec;

   // 3. Strategy & Indicators
   int                emaPeriod;
   ENUM_APPLIED_PRICE emaAppliedPrice;
   int                cePeriod;
   double             ceMultiplier;
   ENUM_TRAIL_FREQ    trailingFrequency;

   // 4. Exit & Overlap Management
   ENUM_EXIT_MODE     exitMode;
   double             fixedRR;
   double             hybridTP1_RR;
   double             hybridClosePct;
   bool               hybridMoveBE;
   ENUM_OVERLAP_MODE  overlapMode;
   int                maxOpenPositions;

   // 5. Risk & Position Sizing
   ENUM_RISK_BASE     riskBase;
   double             riskPercent;
   double             minSLPoints;
   double             maxSLPoints;

   // 6. Visuals, Dashboard & Notifications
   bool               showDashboard;
   bool               drawIndicators;
   int                visualLookbackBars;
   bool               pushNotifications;
   bool               enableTelegram;
   string             telegramBotToken;
   string             telegramChatID;
   double             telegramTrailMinR;

   // 7. Strategy Tester Optimization
   ENUM_TESTER_METRIC testerMetric;
   int                minTesterTrades;
  };

//+------------------------------------------------------------------+
//| Struct State Posisi untuk Trailing Ratchet & Crash Recovery      |
//+------------------------------------------------------------------+
struct SPositionState
  {
   ulong             ticket;
   ENUM_SIGNAL_DIR   direction;
   double            entryPrice;
   double            initialSL;
   double            initialRiskMoney;
   double            initialRiskPoints;
   double            ratchetSL;
   double            lastNotifiedSL;
   bool              partialDone;
   bool              trailRetryPending;
   int               layerIndex;
   datetime          openTime;
  };

//+------------------------------------------------------------------+
//| Struct Informasi Sinyal pada Bar 09:30 ET                        |
//+------------------------------------------------------------------+
struct SSignalInfo
  {
   ENUM_SIGNAL_DIR   direction;
   datetime          barTimeServer;
   datetime          barTimeNY;
   double            closePrice;
   double            emaValue;
   double            ceLongStop;
   double            ceShortStop;
   double            candidateSL;
   bool              isValid;
   string            rejectReason;
  };

#endif // __NYOPEN_EMA_CE_TYPES_MQH__
//+------------------------------------------------------------------+
