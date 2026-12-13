//+------------------------------------------------------------------+
//|                                                 DashboardGUI.mqh |
//|     Panel Kontrol On-Chart, Tombol Interaktif & Visual EMA/CE    |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_DASHBOARD_GUI_MQH__
#define __NYOPEN_EMA_CE_DASHBOARD_GUI_MQH__

#include "Types.mqh"
#include "TimeNY.mqh"
#include "Indicators.mqh"
#include "TradeExecutor.mqh"

//+------------------------------------------------------------------+
//| Kelas CDashboardGUI: Dashboard Ringkas & Visualisasi Indikator   |
//+------------------------------------------------------------------+
class CDashboardGUI
  {
private:
   string            m_symbol;
   SRuntimeConfig    m_cfg;
   string            m_prefix;
   bool              m_initialized;
   bool              m_panelCreated;
   bool              m_emaAdded;
   string            m_addedEmaShortName;
   datetime          m_lastVisualBarTime;
   datetime          m_closeConfirmExpire;
   ulong             m_lastPanelUpdateMs;

   //--- Guard performa: nonaktif saat non-visual backtest & Genetic Optimization
   bool              IsVisualAllowed(void) const
     {
      if(MQLInfoInteger(MQL_OPTIMIZATION))
         return false;
      if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
         return false;
      return true;
     }

   string            ObjName(const string suffix) const
     {
      return m_prefix + suffix;
     }

   void              CreateOrUpdateRect(const string name,
                                          const int x,
                                          const int y,
                                          const int w,
                                          const int h,
                                          const color bgColor,
                                          const color borderColor) const
     {
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);

      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgColor);
      ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, borderColor);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }

   void              CreateOrUpdateLabel(const string name,
                                           const int x,
                                           const int y,
                                           const string text,
                                           const color clr,
                                           const int fontSize = 9,
                                           const string fontName = "Consolas") const
     {
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);

      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetString(0, name, OBJPROP_FONT, fontName);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }

   void              CreateOrUpdateButton(const string name,
                                            const int x,
                                            const int y,
                                            const int w,
                                            const int h,
                                            const string text,
                                            const color textColor,
                                            const color bgColor,
                                            const color borderColor) const
     {
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);

      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI Semibold");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, name, OBJPROP_COLOR, textColor);
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgColor);
      ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, borderColor);
      ObjectSetInteger(0, name, OBJPROP_STATE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }

   void              UpsertTrendSegment(const string name,
                                          const datetime t1,
                                          const double p1,
                                          const datetime t2,
                                          const double p2,
                                          const color clr) const
     {
      if(ObjectFind(0, name) < 0)
        {
         if(!ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2))
            return;
        }
      else
        {
         ObjectMove(0, name, 0, t1, p1);
         ObjectMove(0, name, 1, t2, p2);
        }

      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }

   string            GetAccountTradeModeStr(void) const
     {
      ENUM_ACCOUNT_TRADE_MODE tm = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
      if(tm == ACCOUNT_TRADE_MODE_REAL)
         return "LIVE";
      if(tm == ACCOUNT_TRADE_MODE_CONTEST)
         return "CONTEST";
      return "DEMO";
     }

   string            GetExitModeShort(void) const
     {
      switch(m_cfg.exitMode)
        {
         case EXIT_TRAILING_CE: return "TrailCE";
         case EXIT_FIXED_RR:    return StringFormat("FixRR(1:%.1f)", m_cfg.fixedRR);
         case EXIT_HYBRID:      return StringFormat("Hybrid(%.0f%%@%.1fR)", m_cfg.hybridClosePct, m_cfg.hybridTP1_RR);
         default:               return "Unknown";
        }
     }

   string            GetOverlapModeShort(void) const
     {
      switch(m_cfg.overlapMode)
        {
         case OVERLAP_IGNORE:        return "Ignore";
         case OVERLAP_CLOSE_REVERSE: return "Reverse";
         case OVERLAP_PYRAMID:       return StringFormat("Pyramid(%d)", m_cfg.maxOpenPositions);
         default:                    return "Unknown";
        }
     }

   //--- Membangun kerangka objek panel dashboard sekali saja saat Init
   void              BuildPanel(void)
     {
      if(m_panelCreated || !m_cfg.showDashboard)
         return;

      int x = 14;
      int y = 26;
      int w = 365;
      int h = 236;

      CreateOrUpdateRect(ObjName("BG"), x, y, w, h, C'18,22,28', C'55,68,84');
      CreateOrUpdateLabel(ObjName("HDR"), x + 10, y + 8,
                          StringFormat("NYOpen_EMA_CE v1.0 | %s (%s)", m_symbol, EnumToString(m_cfg.execTimeframe)),
                          C'230,237,243', 10, "Segoe UI Semibold");

      for(int i = 1; i <= 8; i++)
        {
         CreateOrUpdateLabel(ObjName(StringFormat("L%d", i)),
                             x + 10,
                             y + 14 + (i * 19),
                             "...",
                             C'178,190,204',
                             8,
                             "Consolas");
        }

      CreateOrUpdateButton(ObjName("BTN_PAUSE"),
                           x + 10, y + 195, 165, 28,
                           "PAUSE EA", clrWhite, C'38,94,168', C'66,133,214');

      CreateOrUpdateButton(ObjName("BTN_CLOSE"),
                           x + 188, y + 195, 167, 28,
                           "CLOSE ALL", clrWhite, C'165,42,42', C'212,72,72');

      m_panelCreated = true;
     }

public:
                     CDashboardGUI(void)
     {
      m_symbol             = "";
      m_prefix             = "NYCE_";
      m_initialized        = false;
      m_panelCreated       = false;
      m_emaAdded           = false;
      m_addedEmaShortName  = "";
      m_lastVisualBarTime  = 0;
      m_closeConfirmExpire = 0;
      m_lastPanelUpdateMs  = 0;
      ZeroMemory(m_cfg);
     }

                    ~CDashboardGUI(void)
     {
      Deinit();
     }

   //--- Inisialisasi GUI & tempelkan EMA native EA ke chart utama (Q8)
   void              Init(const string symbol, const SRuntimeConfig &cfg, const CIndicators &indicators)
     {
      Deinit();

      m_symbol = symbol;
      m_cfg    = cfg;

      if(!IsVisualAllowed())
         return;

      if(m_cfg.drawIndicators && indicators.GetEMAHandle() != INVALID_HANDLE)
        {
         int beforeTotal = ChartIndicatorsTotal(0, 0);
         if(ChartIndicatorAdd(0, 0, indicators.GetEMAHandle()))
           {
            m_emaAdded = true;
            int afterTotal = ChartIndicatorsTotal(0, 0);
            if(afterTotal > beforeTotal)
               m_addedEmaShortName = ChartIndicatorName(0, 0, afterTotal - 1);
           }
        }

      if(m_cfg.showDashboard)
         BuildPanel();

      m_initialized = true;
     }

   //--- Bersihkan objek chart & indikator visual saat EA dilepas
   void              Deinit(void)
     {
      if(m_emaAdded && m_addedEmaShortName != "")
        {
         ChartIndicatorDelete(0, 0, m_addedEmaShortName);
         m_emaAdded          = false;
         m_addedEmaShortName = "";
        }

      ObjectsDeleteAll(0, m_prefix);
      m_panelCreated      = false;
      m_initialized       = false;
      m_lastVisualBarTime = 0;
      m_closeConfirmExpire= 0;
     }

   //--- Gambar garis Chandelier Exit (rolling window) tanpa file indikator eksternal
   void              DrawChandelierVisual(const CIndicators &indicators)
     {
      if(!IsVisualAllowed() || !m_cfg.drawIndicators)
         return;

      int lookback = MathMax(10, MathMin(m_cfg.visualLookbackBars, 500));
      if(!indicators.IsDataReady(lookback + m_cfg.cePeriod))
         return;

      datetime bar1Time = iTime(m_symbol, m_cfg.execTimeframe, 1);
      if(bar1Time <= 0 || bar1Time == m_lastVisualBarTime)
         return;

      int needBars = lookback + m_cfg.cePeriod;
      datetime timeArr[];
      double   highArr[];
      double   lowArr[];
      double   atrArr[];

      ArraySetAsSeries(timeArr, true);
      ArraySetAsSeries(highArr, true);
      ArraySetAsSeries(lowArr, true);
      ArraySetAsSeries(atrArr, true);

      if(CopyTime(m_symbol, m_cfg.execTimeframe, 1, lookback, timeArr) < lookback)
         return;
      if(CopyHigh(m_symbol, m_cfg.execTimeframe, 1, needBars, highArr) < needBars)
         return;
      if(CopyLow(m_symbol, m_cfg.execTimeframe, 1, needBars, lowArr) < needBars)
         return;
      if(CopyBuffer(indicators.GetATRHandle(), 0, 1, lookback, atrArr) < lookback)
         return;

      double ceLong[];
      double ceShort[];
      ArrayResize(ceLong, lookback);
      ArrayResize(ceShort, lookback);

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      for(int k = 0; k < lookback; k++)
        {
         int hhIdx = ArrayMaximum(highArr, k, m_cfg.cePeriod);
         int llIdx = ArrayMinimum(lowArr, k, m_cfg.cePeriod);
         double atr = atrArr[k];

         if(hhIdx < 0 || llIdx < 0 || atr == EMPTY_VALUE || !MathIsValidNumber(atr) || atr <= 0.0)
           {
            ceLong[k]  = 0.0;
            ceShort[k] = 0.0;
            continue;
           }

         ceLong[k]  = NormalizeDouble(highArr[hhIdx] - (atr * m_cfg.ceMultiplier), digits);
         ceShort[k] = NormalizeDouble(lowArr[llIdx]  + (atr * m_cfg.ceMultiplier), digits);
        }

      for(int k = 0; k < lookback - 1; k++)
        {
         if(ceLong[k] > 0.0 && ceLong[k + 1] > 0.0)
            UpsertTrendSegment(ObjName(StringFormat("CEL_%d", k)),
                               timeArr[k + 1], ceLong[k + 1],
                               timeArr[k], ceLong[k],
                               clrDodgerBlue);

         if(ceShort[k] > 0.0 && ceShort[k + 1] > 0.0)
            UpsertTrendSegment(ObjName(StringFormat("CES_%d", k)),
                               timeArr[k + 1], ceShort[k + 1],
                               timeArr[k], ceShort[k],
                               clrTomato);
        }

      m_lastVisualBarTime = bar1Time;
      ChartRedraw(0);
     }

   //--- Perbarui informasi dashboard & status konfirmasi tombol
   void              Update(const CTimeNY &timeNY,
                            const CIndicators &indicators,
                            const CTradeExecutor &executor,
                            const bool isPaused,
                            const bool forceImmediate = false)
     {
      if(!IsVisualAllowed() || !m_cfg.showDashboard)
         return;

      if(!m_panelCreated)
         BuildPanel();

      // Throttle pembaruan panel (maks ~4x/detik) kecuali saat klik tombol
      ulong nowMs = GetTickCount64();
      if(!forceImmediate && m_lastPanelUpdateMs > 0 && (nowMs - m_lastPanelUpdateMs) < 250)
         return;
      m_lastPanelUpdateMs = nowMs;

      // Cek timeout konfirmasi 2-klik tombol CLOSE ALL (5 detik)
      datetime localNow = TimeLocal();
      if(m_closeConfirmExpire > 0 && localNow > m_closeConfirmExpire)
         m_closeConfirmExpire = 0;

      datetime srvNow = TimeCurrent();
      datetime nyNow  = timeNY.ServerToNY(srvNow);
      int digits      = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      string accCur   = AccountInfoString(ACCOUNT_CURRENCY);

      // Hitung total posisi, lot, Floating Net PnL (Profit + Swap + Commission), & R-Multiple
      int activeCount       = executor.GetActiveStateCount();
      double totalLots      = 0.0;
      double totalNetPnL    = 0.0;
      double totalRiskMoney = 0.0;
      double displaySL      = 0.0;
      ENUM_SIGNAL_DIR mainDir = SIGNAL_NONE;

      for(int i = 0; i < activeCount; i++)
        {
         SPositionState st;
         if(!executor.GetStateAt(i, st))
            continue;
         if(!PositionSelectByTicket(st.ticket))
            continue;

         mainDir         = st.direction;
         totalLots      += PositionGetDouble(POSITION_VOLUME);
         totalNetPnL    += PositionGetDouble(POSITION_PROFIT) +
                           PositionGetDouble(POSITION_SWAP) +
                           PositionGetDouble(POSITION_COMMISSION);
         totalRiskMoney += st.initialRiskMoney;
         displaySL       = PositionGetDouble(POSITION_SL);
         if(displaySL <= 0.0)
            displaySL = st.ratchetSL;
        }

      double totalR = (totalRiskMoney > 0.0) ? (totalNetPnL / totalRiskMoney) : 0.0;

      double ceLong = 0.0, ceShort = 0.0;
      indicators.GetChandelierOnClosedBar(ceLong, ceShort);

      double spreadPts = (SymbolInfoDouble(m_symbol, SYMBOL_POINT) > 0.0)
                         ? ((SymbolInfoDouble(m_symbol, SYMBOL_ASK) - SymbolInfoDouble(m_symbol, SYMBOL_BID)) / SymbolInfoDouble(m_symbol, SYMBOL_POINT))
                         : (double)SymbolInfoInteger(m_symbol, SYMBOL_SPREAD);

      // Baris 1: Status EA & Mode Akun
      string l1 = StringFormat("Status: %-6s | Acc: %s (%s)",
                               (isPaused ? "PAUSED" : "ACTIVE"),
                               GetAccountTradeModeStr(),
                               (executor.IsNetting() ? "Netting" : "Hedging"));
      color c1 = isPaused ? clrOrange : clrLimeGreen;

      // Baris 2 & 3: Server Time & NY Time
      string l2 = StringFormat("Server: %s", TimeToString(srvNow, TIME_DATE | TIME_MINUTES | TIME_SECONDS));
      string l3 = StringFormat("NY(ET): %s %s",
                               TimeToString(nyNow, TIME_DATE | TIME_MINUTES | TIME_SECONDS),
                               (StringFind(timeNY.GetNYTimezoneLabel(srvNow), "EDT") >= 0 ? "EDT" : "EST"));

      // Baris 4: Posisi Aktif
      string dirStr = (mainDir == SIGNAL_BUY) ? "BUY" : ((mainDir == SIGNAL_SELL) ? "SELL" : "FLAT");
      string l4 = (activeCount > 0)
                  ? StringFormat("Pos   : %s x%d | Lot: %.2f", dirStr, activeCount, totalLots)
                  : "Pos   : FLAT (Menunggu sesi 09:30 ET)";

      // Baris 5: Floating PnL (incl. Swap+Comm) & R-Multiple
      string l5 = (activeCount > 0)
                  ? StringFormat("Float : %+.2f %s (%+.2fR)", totalNetPnL, accCur, totalR)
                  : StringFormat("Float : 0.00 %s (0.00R)", accCur);
      color c5 = (activeCount == 0) ? C'178,190,204' : ((totalNetPnL >= 0.0) ? clrLimeGreen : clrTomato);

      // Baris 6: Trailing SL & CE aktif (otomatis pilih CE_L atau CE_S sesuai arah posisi)
      string ceActiveLabel = (mainDir == SIGNAL_SELL) ? "CE_S" : "CE_L";
      double ceActiveVal   = (mainDir == SIGNAL_SELL) ? ceShort : ceLong;
      string l6 = (activeCount > 0)
                  ? StringFormat("Trail : SL=%.*f | %s=%.*f", digits, displaySL, ceActiveLabel, digits, ceActiveVal)
                  : StringFormat("CE    : L=%.*f | S=%.*f", digits, ceLong, digits, ceShort);

      // Baris 7: Exit & Overlap
      string l7 = StringFormat("Rule  : %s | %s", GetExitModeShort(), GetOverlapModeShort());

      // Baris 8: Spread & Balance
      string l8 = StringFormat("Spread: %.1f pts | Bal: %.2f %s",
                               spreadPts, AccountInfoDouble(ACCOUNT_BALANCE), accCur);

      ObjectSetString(0, ObjName("L1"), OBJPROP_TEXT, l1);
      ObjectSetInteger(0, ObjName("L1"), OBJPROP_COLOR, c1);
      ObjectSetString(0, ObjName("L2"), OBJPROP_TEXT, l2);
      ObjectSetString(0, ObjName("L3"), OBJPROP_TEXT, l3);
      ObjectSetString(0, ObjName("L4"), OBJPROP_TEXT, l4);
      ObjectSetString(0, ObjName("L5"), OBJPROP_TEXT, l5);
      ObjectSetInteger(0, ObjName("L5"), OBJPROP_COLOR, c5);
      ObjectSetString(0, ObjName("L6"), OBJPROP_TEXT, l6);
      ObjectSetString(0, ObjName("L7"), OBJPROP_TEXT, l7);
      ObjectSetString(0, ObjName("L8"), OBJPROP_TEXT, l8);

      // Perbarui tampilan tombol PAUSE / RESUME
      string pauseText = isPaused ? "RESUME EA" : "PAUSE EA";
      color  pauseBg   = isPaused ? C'40,138,80' : C'38,94,168';
      ObjectSetString(0, ObjName("BTN_PAUSE"), OBJPROP_TEXT, pauseText);
      ObjectSetInteger(0, ObjName("BTN_PAUSE"), OBJPROP_BGCOLOR, pauseBg);

      // Perbarui tampilan tombol CLOSE ALL (konfirmasi 2-klik 5 detik)
      if(m_closeConfirmExpire > 0)
        {
         int rem = (int)MathMax(1, (long)(m_closeConfirmExpire - localNow));
         ObjectSetString(0, ObjName("BTN_CLOSE"), OBJPROP_TEXT, StringFormat("CONFIRM? (%ds)", rem));
         ObjectSetInteger(0, ObjName("BTN_CLOSE"), OBJPROP_BGCOLOR, C'210,105,15');
        }
      else
        {
         ObjectSetString(0, ObjName("BTN_CLOSE"), OBJPROP_TEXT, "CLOSE ALL");
         ObjectSetInteger(0, ObjName("BTN_CLOSE"), OBJPROP_BGCOLOR, C'165,42,42');
        }

      ChartRedraw(0);
     }

   //--- Menangani klik tombol di chart (Pause/Resume & Emergency Close All 2-klik)
   ENUM_GUI_ACTION   OnChartEvent(const int id,
                                  const long &lparam,
                                  const double &dparam,
                                  const string &sparam)
     {
      if(!IsVisualAllowed() || !m_cfg.showDashboard)
         return GUI_ACTION_NONE;

      if(id != CHARTEVENT_OBJECT_CLICK)
         return GUI_ACTION_NONE;

      if(sparam == ObjName("BTN_PAUSE"))
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         return GUI_ACTION_TOGGLE_PAUSE;
        }

      if(sparam == ObjName("BTN_CLOSE"))
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         datetime localNow = TimeLocal();
         if(m_closeConfirmExpire > 0 && localNow <= m_closeConfirmExpire)
           {
            m_closeConfirmExpire = 0;
            return GUI_ACTION_CLOSE_ALL;
           }
         m_closeConfirmExpire = localNow + 5;
         return GUI_ACTION_NONE;
        }

      return GUI_ACTION_NONE;
     }
  };

#endif // __NYOPEN_EMA_CE_DASHBOARD_GUI_MQH__
//+------------------------------------------------------------------+
