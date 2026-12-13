//+------------------------------------------------------------------+
//|                                                   Indicators.mqh |
//|   Handle iMA() & iATR(), Native Chandelier Exit & Signal Engine  |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_INDICATORS_MQH__
#define __NYOPEN_EMA_CE_INDICATORS_MQH__

#include "Types.mqh"

//+------------------------------------------------------------------+
//| Kelas CIndicators: Menghitung EMA & Chandelier Exit secara native|
//+------------------------------------------------------------------+
class CIndicators
  {
private:
   string             m_symbol;
   ENUM_TIMEFRAMES    m_tf;
   int                m_emaPeriod;
   ENUM_APPLIED_PRICE m_emaAppliedPrice;
   int                m_cePeriod;
   double             m_ceMultiplier;

   int                m_emaHandle;
   int                m_atrHandle;

public:
                     CIndicators(void)
     {
      m_symbol          = "";
      m_tf              = PERIOD_M5;
      m_emaPeriod       = 12;
      m_emaAppliedPrice = PRICE_CLOSE;
      m_cePeriod        = 22;
      m_ceMultiplier    = 8.0;
      m_emaHandle       = INVALID_HANDLE;
      m_atrHandle       = INVALID_HANDLE;
     }

                    ~CIndicators(void)
     {
      Deinit();
     }

   //--- Inisialisasi handle iMA dan iATR native
   bool              Init(const string symbol, const SRuntimeConfig &cfg)
     {
      Deinit();

      m_symbol          = symbol;
      m_tf              = cfg.execTimeframe;
      m_emaPeriod       = cfg.emaPeriod;
      m_emaAppliedPrice = cfg.emaAppliedPrice;
      m_cePeriod        = cfg.cePeriod;
      m_ceMultiplier    = cfg.ceMultiplier;

      m_emaHandle = iMA(m_symbol, m_tf, m_emaPeriod, 0, MODE_EMA, m_emaAppliedPrice);
      if(m_emaHandle == INVALID_HANDLE)
        {
         PrintFormat("[INDICATORS ERROR] Gagal membuat handle iMA(%s, %s, %d), err=%d",
                     m_symbol, EnumToString(m_tf), m_emaPeriod, GetLastError());
         return false;
        }

      m_atrHandle = iATR(m_symbol, m_tf, m_cePeriod);
      if(m_atrHandle == INVALID_HANDLE)
        {
         PrintFormat("[INDICATORS ERROR] Gagal membuat handle iATR(%s, %s, %d), err=%d",
                     m_symbol, EnumToString(m_tf), m_cePeriod, GetLastError());
         Deinit();
         return false;
        }

      return true;
     }

   //--- Melepas handle indikator saat EA berhenti atau re-init
   void              Deinit(void)
     {
      if(m_emaHandle != INVALID_HANDLE)
        {
         IndicatorRelease(m_emaHandle);
         m_emaHandle = INVALID_HANDLE;
        }
      if(m_atrHandle != INVALID_HANDLE)
        {
         IndicatorRelease(m_atrHandle);
         m_atrHandle = INVALID_HANDLE;
        }
     }

   int               GetEMAHandle(void) const { return m_emaHandle; }
   int               GetATRHandle(void) const { return m_atrHandle; }

   //--- Memastikan jumlah bar & kalkulasi indikator mencukupi sebelum membaca nilai
   bool              IsDataReady(const int minBars = 0) const
     {
      if(m_emaHandle == INVALID_HANDLE || m_atrHandle == INVALID_HANDLE)
         return false;

      int required = MathMax(minBars, MathMax(m_emaPeriod, m_cePeriod) + 5);

      if(Bars(m_symbol, m_tf) < required)
         return false;
      if(BarsCalculated(m_emaHandle) < required)
         return false;
      if(BarsCalculated(m_atrHandle) < required)
         return false;

      return true;
     }

   //--- Membaca nilai EMA pada shift tertentu
   bool              GetEMA(const int shift, double &outValue) const
     {
      outValue = 0.0;
      if(m_emaHandle == INVALID_HANDLE || shift < 0)
         return false;

      double buf[];
      if(CopyBuffer(m_emaHandle, 0, shift, 1, buf) != 1)
         return false;

      if(buf[0] == EMPTY_VALUE || !MathIsValidNumber(buf[0]))
         return false;

      outValue = buf[0];
      return true;
     }

   //--- Membaca nilai ATR pada shift tertentu
   bool              GetATR(const int shift, double &outValue) const
     {
      outValue = 0.0;
      if(m_atrHandle == INVALID_HANDLE || shift < 0)
         return false;

      double buf[];
      if(CopyBuffer(m_atrHandle, 0, shift, 1, buf) != 1)
         return false;

      if(buf[0] == EMPTY_VALUE || !MathIsValidNumber(buf[0]) || buf[0] <= 0.0)
         return false;

      outValue = buf[0];
      return true;
     }

   //--- Mengambil Highest High selama 'count' bar mulai dari 'startShift'
   bool              GetHighestHigh(const int startShift, const int count, double &outHigh) const
     {
      outHigh = 0.0;
      if(startShift < 0 || count <= 0)
         return false;

      int idx = iHighest(m_symbol, m_tf, MODE_HIGH, count, startShift);
      if(idx < 0)
         return false;

      double h = iHigh(m_symbol, m_tf, idx);
      if(!MathIsValidNumber(h) || h <= 0.0)
         return false;

      outHigh = h;
      return true;
     }

   //--- Mengambil Lowest Low selama 'count' bar mulai dari 'startShift'
   bool              GetLowestLow(const int startShift, const int count, double &outLow) const
     {
      outLow = 0.0;
      if(startShift < 0 || count <= 0)
         return false;

      int idx = iLowest(m_symbol, m_tf, MODE_LOW, count, startShift);
      if(idx < 0)
         return false;

      double l = iLow(m_symbol, m_tf, idx);
      if(!MathIsValidNumber(l) || l <= 0.0)
         return false;

      outLow = l;
      return true;
     }

   //--- Menghitung Chandelier Exit Long & Short Stop (standar High/Low Chuck LeBeau)
   bool              GetChandelierStops(const int hhllShift,
                                          const int atrShift,
                                          double &outLongStop,
                                          double &outShortStop) const
     {
      outLongStop  = 0.0;
      outShortStop = 0.0;

      double hh  = 0.0;
      double ll  = 0.0;
      double atr = 0.0;

      if(!GetHighestHigh(hhllShift, m_cePeriod, hh))
         return false;
      if(!GetLowestLow(hhllShift, m_cePeriod, ll))
         return false;
      if(!GetATR(atrShift, atr))
         return false;

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      outLongStop  = NormalizeDouble(hh - (atr * m_ceMultiplier), digits);
      outShortStop = NormalizeDouble(ll + (atr * m_ceMultiplier), digits);

      return true;
     }

   //--- Mengambil Chandelier Exit murni pada bar yang baru close (shift = 1)
   bool              GetChandelierOnClosedBar(double &outLongStop, double &outShortStop) const
     {
      return GetChandelierStops(1, 1, outLongStop, outShortStop);
     }

   //--- Mengambil Chandelier Exit untuk trailing sesuai frekuensi (On New Bar vs On Tick)
   //    Sesuai Q11: TRAIL_ON_TICK menyertakan High[0]/Low[0] dengan ATR[1]
   bool              GetChandelierForTrailing(const ENUM_TRAIL_FREQ freq,
                                                double &outLongStop,
                                                double &outShortStop) const
     {
      if(freq == TRAIL_ON_TICK)
         return GetChandelierStops(0, 1, outLongStop, outShortStop);

      return GetChandelierStops(1, 1, outLongStop, outShortStop);
     }

   //--- Menghitung SL hasil ratchet satu arah (Q1: Per-Position Ratchet)
   double            ComputeRatchetSL(const ENUM_SIGNAL_DIR dir,
                                      const double currentSL,
                                      const double candidateCE) const
     {
      if(candidateCE <= 0.0)
         return currentSL;

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      double normCand = NormalizeDouble(candidateCE, digits);

      if(dir == SIGNAL_BUY)
        {
         if(currentSL <= 0.0)
            return normCand;
         return NormalizeDouble(MathMax(currentSL, normCand), digits);
        }

      if(dir == SIGNAL_SELL)
        {
         if(currentSL <= 0.0)
            return normCand;
         return NormalizeDouble(MathMin(currentSL, normCand), digits);
        }

      return currentSL;
     }

   //--- Evaluasi sinyal entry murni pada shift = 1 (tanpa look-ahead bias)
   bool              EvaluateEntrySignal(const datetime barTimeServer,
                                         const datetime barTimeNY,
                                         SSignalInfo &outSig) const
     {
      ZeroMemory(outSig);
      outSig.direction     = SIGNAL_NONE;
      outSig.barTimeServer = barTimeServer;
      outSig.barTimeNY     = barTimeNY;
      outSig.isValid       = false;

      if(!IsDataReady())
        {
         outSig.rejectReason = "Data histori/indikator belum siap";
         return false;
        }

      double close1 = iClose(m_symbol, m_tf, 1);
      if(!MathIsValidNumber(close1) || close1 <= 0.0)
        {
         outSig.rejectReason = "Harga Close[1] tidak valid";
         return false;
        }

      double ema1    = 0.0;
      double ceLong  = 0.0;
      double ceShort = 0.0;

      if(!GetEMA(1, ema1))
        {
         outSig.rejectReason = "Nilai EMA[1] belum tersedia";
         return false;
        }

      if(!GetChandelierOnClosedBar(ceLong, ceShort))
        {
         outSig.rejectReason = "Nilai Chandelier Exit[1] gagal dihitung";
         return false;
        }

      outSig.closePrice  = close1;
      outSig.emaValue    = ema1;
      outSig.ceLongStop  = ceLong;
      outSig.ceShortStop = ceShort;

      if(close1 > ema1)
        {
         outSig.direction   = SIGNAL_BUY;
         outSig.candidateSL = ceLong;
         outSig.isValid     = true;
         return true;
        }

      if(close1 < ema1)
        {
         outSig.direction   = SIGNAL_SELL;
         outSig.candidateSL = ceShort;
         outSig.isValid     = true;
         return true;
        }

      outSig.rejectReason = "Close[1] tepat sama dengan EMA[1] (netral)";
      return false;
     }
  };

#endif // __NYOPEN_EMA_CE_INDICATORS_MQH__
//+------------------------------------------------------------------+
