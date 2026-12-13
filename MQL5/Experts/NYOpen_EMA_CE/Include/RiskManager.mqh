//+------------------------------------------------------------------+
//|                                                  RiskManager.mqh |
//|     Kalkulasi Lot Dinamis, Validasi Margin, Spread & StopsLevel  |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_RISK_MANAGER_MQH__
#define __NYOPEN_EMA_CE_RISK_MANAGER_MQH__

#include "Types.mqh"

//+------------------------------------------------------------------+
//| Struct Hasil Rencana Risiko & Sizing Sebelum Eksekusi            |
//+------------------------------------------------------------------+
struct SRiskPlan
  {
   bool              isValid;
   string            rejectReason;
   double            entryPrice;
   double            stopLoss;
   double            takeProfit;
   double            lotSize;
   double            slDistancePoints;
   double            riskMoneyTarget;
   double            actualRiskMoney;
   double            spreadPoints;
  };

//+------------------------------------------------------------------+
//| Kelas CRiskManager: Validasi Eksekusi & Position Sizing Presisi  |
//+------------------------------------------------------------------+
class CRiskManager
  {
private:
   string            m_symbol;
   SRuntimeConfig    m_cfg;

   //--- Menghitung jumlah digit desimal dari SYMBOL_VOLUME_STEP
   int               GetVolumeStepDigits(const double volStep) const
     {
      double step = volStep;
      int digits = 0;
      while(digits < 8 && MathAbs(MathRound(step) - step) > 1e-8)
        {
         step *= 10.0;
         digits++;
        }
      return digits;
     }

public:
                     CRiskManager(void)
     {
      m_symbol = "";
      ZeroMemory(m_cfg);
     }

   void              Init(const string symbol, const SRuntimeConfig &cfg)
     {
      m_symbol = symbol;
      m_cfg    = cfg;
     }

   //--- Normalisasi harga ke kelipatan SYMBOL_TRADE_TICK_SIZE dan SYMBOL_DIGITS
   double            NormalizePrice(const double price) const
     {
      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      double tickSize = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickSize > 0.0)
        {
         double rounded = MathRound(price / tickSize) * tickSize;
         return NormalizeDouble(rounded, digits);
        }
      return NormalizeDouble(price, digits);
     }

   //--- Normalisasi lot ke bawah (floor) agar tidak pernah melebihi batas risiko
   double            NormalizeVolumeFloor(const double rawLot) const
     {
      double volMin  = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double volMax  = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      double volStep = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);

      if(volMin <= 0.0)
         volMin = 0.01;
      if(volStep <= 0.0)
         volStep = volMin;

      int stepDigits = GetVolumeStepDigits(volStep);
      double steps   = MathFloor((rawLot + 1e-12) / volStep);
      double lot     = NormalizeDouble(steps * volStep, stepDigits);

      if(volMax > 0.0 && lot > volMax)
        {
         double maxSteps = MathFloor((volMax + 1e-12) / volStep);
         lot = NormalizeDouble(maxSteps * volStep, stepDigits);
        }

      if(lot < volMin)
         return 0.0;

      return lot;
     }

   //--- Validasi Max Spread Filter saat entry
   bool              CheckSpread(double &outSpreadPoints, string &outReason) const
     {
      outReason = "";
      double ask   = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid   = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      if(ask <= 0.0 || bid <= 0.0 || point <= 0.0)
        {
         outSpreadPoints = 0.0;
         outReason = "Harga Bid/Ask atau Point tidak valid";
         return false;
        }

      outSpreadPoints = (ask - bid) / point;
      if(m_cfg.maxSpreadPoints > 0 && outSpreadPoints > (double)m_cfg.maxSpreadPoints)
        {
         outReason = StringFormat("Spread %.1f pts melebihi batas MaxSpreadPoints=%d",
                                  outSpreadPoints, m_cfg.maxSpreadPoints);
         return false;
        }
      return true;
     }

   //--- Validasi posisi & jarak Initial SL Chandelier Exit (Q2: skip jika invalid)
   bool              ValidateInitialSL(const ENUM_SIGNAL_DIR dir,
                                       const double bid,
                                       const double ask,
                                       const double candidateSL,
                                       double &outNormSL,
                                       double &outSLDistPoints,
                                       string &outReason) const
     {
      outReason        = "";
      outNormSL        = NormalizePrice(candidateSL);
      outSLDistPoints  = 0.0;

      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      if(point <= 0.0)
        {
         outReason = "SYMBOL_POINT tidak valid";
         return false;
        }

      double stopsLevelPts = (double)SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL);

      if(dir == SIGNAL_BUY)
        {
         if(outNormSL <= 0.0 || outNormSL >= bid)
           {
            outReason = StringFormat("CE Long Stop (%.5f) tidak valid terhadap Bid (%.5f)", outNormSL, bid);
            return false;
           }
         double distPrice = bid - outNormSL;
         outSLDistPoints  = distPrice / point;

         if(stopsLevelPts > 0.0 && distPrice <= stopsLevelPts * point)
           {
            outReason = StringFormat("Jarak SL BUY (%.1f pts) <= StopsLevel (%.0f pts)",
                                     outSLDistPoints, stopsLevelPts);
            return false;
           }
        }
      else if(dir == SIGNAL_SELL)
        {
         if(outNormSL <= 0.0 || outNormSL <= ask)
           {
            outReason = StringFormat("CE Short Stop (%.5f) tidak valid terhadap Ask (%.5f)", outNormSL, ask);
            return false;
           }
         double distPrice = outNormSL - ask;
         outSLDistPoints  = distPrice / point;

         if(stopsLevelPts > 0.0 && distPrice <= stopsLevelPts * point)
           {
            outReason = StringFormat("Jarak SL SELL (%.1f pts) <= StopsLevel (%.0f pts)",
                                     outSLDistPoints, stopsLevelPts);
            return false;
           }
        }
      else
        {
         outReason = "Arah sinyal netral";
         return false;
        }

      if(m_cfg.minSLPoints > 0.0 && outSLDistPoints < m_cfg.minSLPoints)
        {
         outReason = StringFormat("Jarak SL (%.1f pts) < MinSLPoints (%.1f)",
                                  outSLDistPoints, m_cfg.minSLPoints);
         return false;
        }

      if(m_cfg.maxSLPoints > 0.0 && outSLDistPoints > m_cfg.maxSLPoints)
        {
         outReason = StringFormat("Jarak SL (%.1f pts) > MaxSLPoints (%.1f)",
                                  outSLDistPoints, m_cfg.maxSLPoints);
         return false;
        }

      return true;
     }

   //--- Menghitung Lot Size presisi + validasi kecukupan margin via OrderCalcMargin()
   bool              CalculateLotSize(const ENUM_SIGNAL_DIR dir,
                                      const double entryPrice,
                                      const double stopLoss,
                                      double &outLot,
                                      double &outRiskTarget,
                                      double &outActualRisk,
                                      string &outReason) const
     {
      outLot        = 0.0;
      outRiskTarget = 0.0;
      outActualRisk = 0.0;
      outReason     = "";

      double baseCapital = (m_cfg.riskBase == RISK_EQUITY)
                           ? AccountInfoDouble(ACCOUNT_EQUITY)
                           : AccountInfoDouble(ACCOUNT_BALANCE);
      if(baseCapital <= 0.0)
        {
         outReason = "Modal Balance/Equity tidak valid";
         return false;
        }

      outRiskTarget = baseCapital * (m_cfg.riskPercent / 100.0);

      double tickSize  = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);

      if(tickSize <= 0.0 || tickValue <= 0.0)
        {
         outReason = "TickSize atau TickValue broker tidak valid";
         return false;
        }

      double priceDist = MathAbs(entryPrice - stopLoss);
      if(priceDist <= 0.0)
        {
         outReason = "Jarak entry ke SL nol";
         return false;
        }

      double lossPerLot = (priceDist / tickSize) * tickValue;
      if(lossPerLot <= 0.0)
        {
         outReason = "Kalkulasi lossPerLot tidak valid";
         return false;
        }

      double rawLot = outRiskTarget / lossPerLot;
      outLot = NormalizeVolumeFloor(rawLot);
      if(outLot <= 0.0)
        {
         outReason = StringFormat("Lot terhitung (%.4f) di bawah SYMBOL_VOLUME_MIN", rawLot);
         return false;
        }

      // Validasi kecukupan margin via OrderCalcMargin()
      ENUM_ORDER_TYPE orderType = (dir == SIGNAL_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double reqMargin  = 0.0;
      double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      double safeMargin = freeMargin * 0.95; // Buffer 5% untuk fluktuasi spread/tick

      if(OrderCalcMargin(orderType, m_symbol, outLot, entryPrice, reqMargin))
        {
         if(reqMargin > safeMargin)
           {
            if(safeMargin <= 0.0 || reqMargin <= 0.0)
              {
               outReason = "Free margin tidak mencukupi untuk membuka posisi";
               return false;
              }

            double scaledLot = outLot * (safeMargin / reqMargin);
            outLot = NormalizeVolumeFloor(scaledLot);
            if(outLot <= 0.0)
              {
               outReason = "Free margin tidak cukup untuk volume minimum";
               return false;
              }

            // Pastikan kembali setelah pembulatan floor
            double volMin  = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
            double volStep = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
            int stepDigits = GetVolumeStepDigits(volStep > 0.0 ? volStep : 0.01);

            while(outLot >= volMin && OrderCalcMargin(orderType, m_symbol, outLot, entryPrice, reqMargin) && reqMargin > safeMargin)
              {
               outLot = NormalizeDouble(outLot - volStep, stepDigits);
              }

            if(outLot < volMin)
              {
               outReason = "Free margin tidak cukup setelah penyesuaian step";
               return false;
              }
           }
        }

      outActualRisk = outLot * lossPerLot;
      return true;
     }

   //--- Menyusun rencana eksekusi & risiko lengkap dari sinyal entry
   bool              BuildRiskPlan(const SSignalInfo &sig, SRiskPlan &outPlan) const
     {
      ZeroMemory(outPlan);
      outPlan.isValid = false;

      if(!sig.isValid || sig.direction == SIGNAL_NONE)
        {
         outPlan.rejectReason = sig.rejectReason;
         return false;
        }

      if(!CheckSpread(outPlan.spreadPoints, outPlan.rejectReason))
         return false;

      double ask   = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid   = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      if(ask <= 0.0 || bid <= 0.0 || point <= 0.0)
        {
         outPlan.rejectReason = "Quote Bid/Ask tidak tersedia";
         return false;
        }

      outPlan.entryPrice = (sig.direction == SIGNAL_BUY) ? ask : bid;

      if(!ValidateInitialSL(sig.direction,
                            bid,
                            ask,
                            sig.candidateSL,
                            outPlan.stopLoss,
                            outPlan.slDistancePoints,
                            outPlan.rejectReason))
         return false;

      // Hitung lot menggunakan jarak dari harga eksekusi aktual ke SL
      if(!CalculateLotSize(sig.direction,
                           outPlan.entryPrice,
                           outPlan.stopLoss,
                           outPlan.lotSize,
                           outPlan.riskMoneyTarget,
                           outPlan.actualRiskMoney,
                           outPlan.rejectReason))
         return false;

      // Hitung TP hanya jika mode EXIT_FIXED_RR
      outPlan.takeProfit = 0.0;
      if(m_cfg.exitMode == EXIT_FIXED_RR)
        {
         double slDistPrice = MathAbs(outPlan.entryPrice - outPlan.stopLoss);
         double rawTP = (sig.direction == SIGNAL_BUY)
                        ? (outPlan.entryPrice + slDistPrice * m_cfg.fixedRR)
                        : (outPlan.entryPrice - slDistPrice * m_cfg.fixedRR);

         outPlan.takeProfit = NormalizePrice(rawTP);
         double stopsLevelPts = (double)SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL);

         if(sig.direction == SIGNAL_BUY && stopsLevelPts > 0.0 && (outPlan.takeProfit - bid) <= stopsLevelPts * point)
           {
            outPlan.rejectReason = "Jarak TP BUY <= StopsLevel broker";
            return false;
           }
         if(sig.direction == SIGNAL_SELL && stopsLevelPts > 0.0 && (ask - outPlan.takeProfit) <= stopsLevelPts * point)
           {
            outPlan.rejectReason = "Jarak TP SELL <= StopsLevel broker";
            return false;
           }
        }

      outPlan.isValid = true;
      return true;
     }

   //--- Validasi keamanan sebelum PositionModify SL (StopsLevel, FreezeLevel, & arah ratchet)
   bool              CanModifySL(const ENUM_SIGNAL_DIR dir,
                                 const double currentSL,
                                 const double newSL,
                                 const double bid,
                                 const double ask,
                                 string &outReason) const
     {
      outReason = "";
      if(newSL <= 0.0)
        {
         outReason = "Target SL <= 0";
         return false;
        }

      double tickSize      = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      double point         = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double stopsLevelPts = (double)SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double freezePts     = (double)SymbolInfoInteger(m_symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      double minStep       = (tickSize > 0.0) ? tickSize : point;

      double normNew = NormalizePrice(newSL);

      if(dir == SIGNAL_BUY)
        {
         if(currentSL > 0.0 && (normNew - currentSL) < (minStep * 0.5))
           {
            outReason = "SL BUY belum naik cukup signifikan";
            return false;
           }
         if(normNew >= bid)
           {
            outReason = "SL BUY melewati/menyentuh Bid";
            return false;
           }
         if(stopsLevelPts > 0.0 && (bid - normNew) <= stopsLevelPts * point)
           {
            outReason = "SL BUY terblokir StopsLevel";
            return false;
           }
         if(freezePts > 0.0)
           {
            if((bid - normNew) <= freezePts * point || (currentSL > 0.0 && (bid - currentSL) <= freezePts * point))
              {
               outReason = "SL BUY terblokir FreezeLevel";
               return false;
              }
           }
         return true;
        }

      if(dir == SIGNAL_SELL)
        {
         if(currentSL > 0.0 && (currentSL - normNew) < (minStep * 0.5))
           {
            outReason = "SL SELL belum turun cukup signifikan";
            return false;
           }
         if(normNew <= ask)
           {
            outReason = "SL SELL melewati/menyentuh Ask";
            return false;
           }
         if(stopsLevelPts > 0.0 && (normNew - ask) <= stopsLevelPts * point)
           {
            outReason = "SL SELL terblokir StopsLevel";
            return false;
           }
         if(freezePts > 0.0)
           {
            if((normNew - ask) <= freezePts * point || (currentSL > 0.0 && (currentSL - ask) <= freezePts * point))
              {
               outReason = "SL SELL terblokir FreezeLevel";
               return false;
              }
           }
         return true;
        }

      outReason = "Arah posisi tidak valid";
      return false;
     }

   //--- Menghitung lot untuk Partial Close EXIT_HYBRID (Q9: skip jika tidak bisa dipecah >= VolMin)
   bool              CalculatePartialCloseLot(const double currentVolume,
                                              double &outCloseLot,
                                              string &outReason) const
     {
      outCloseLot = 0.0;
      outReason   = "";

      double volMin  = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double volStep = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      if(volMin <= 0.0)
         volMin = 0.01;
      if(volStep <= 0.0)
         volStep = volMin;

      int stepDigits = GetVolumeStepDigits(volStep);
      double rawClose = currentVolume * (m_cfg.hybridClosePct / 100.0);
      outCloseLot = NormalizeVolumeFloor(rawClose);

      double remainLot = NormalizeDouble(currentVolume - outCloseLot, stepDigits);

      if(outCloseLot < volMin || remainLot < volMin)
        {
         outCloseLot = 0.0;
         outReason = StringFormat("Partial close dilewati: volume %.2f terlalu kecil untuk dipecah (VolMin=%.2f)",
                                  currentVolume, volMin);
         return false;
        }

      return true;
     }
  };

#endif // __NYOPEN_EMA_CE_RISK_MANAGER_MQH__
//+------------------------------------------------------------------+
