//+------------------------------------------------------------------+
//|                                                TradeExecutor.mqh |
//|     Eksekusi CTrade, Hedging/Netting, Partial Close & Trailing   |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_TRADE_EXECUTOR_MQH__
#define __NYOPEN_EMA_CE_TRADE_EXECUTOR_MQH__

#include <Trade\Trade.mqh>
#include "Types.mqh"
#include "Indicators.mqh"
#include "RiskManager.mqh"
#include "StatePersistence.mqh"
#include "Notifier.mqh"

//+------------------------------------------------------------------+
//| Kelas CTradeExecutor: Manajemen Order & Lifecycle Posisi         |
//+------------------------------------------------------------------+
class CTradeExecutor
  {
private:
   CTrade                   m_trade;
   string                   m_symbol;
   SRuntimeConfig           m_cfg;
   bool                     m_isNetting;
   ENUM_ORDER_TYPE_FILLING  m_fillingMode;
   SPositionState           m_states[];
   CNotifier               *m_notifier;
   CStatePersistence       *m_persistence;
   bool                     m_stateDirty;

   //--- Auto-detect mode filling yang didukung broker untuk simbol ini
   ENUM_ORDER_TYPE_FILLING  DetectFillingMode(void) const
     {
      long fillingFlags = SymbolInfoInteger(m_symbol, SYMBOL_FILLING_MODE);
      if((fillingFlags & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
         return ORDER_FILLING_FOK;
      if((fillingFlags & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
         return ORDER_FILLING_IOC;
      return ORDER_FILLING_RETURN;
     }

   //--- Cek apakah sebuah tiket posisi merupakan milik EA (simbol + magic/tracked)
   bool                     IsOwnPosition(const ulong ticket) const
     {
      if(!PositionSelectByTicket(ticket))
         return false;

      string sym = PositionGetString(POSITION_SYMBOL);
      if(sym != m_symbol)
         return false;

      ulong magic = (ulong)PositionGetInteger(POSITION_MAGIC);
      if(magic == m_cfg.magicNumber)
         return true;

      // Di akun Netting, posisi agregat tetap diakui jika tiketnya sudah tercatat oleh EA
      if(m_isNetting && FindStateIndexByTicket(ticket) >= 0)
         return true;

      return false;
     }

   //--- Cari indeks state berdasarkan tiket posisi
   int                      FindStateIndexByTicket(const ulong ticket) const
     {
      int total = ArraySize(m_states);
      for(int i = 0; i < total; i++)
        {
         if(m_states[i].ticket == ticket)
            return i;
        }
      return -1;
     }

   //--- Cek apakah tiket masih ada di daftar posisi terbuka MT5
   bool                     IsTicketStillOpen(const ulong ticket) const
     {
      if(!PositionSelectByTicket(ticket))
         return false;
      return (PositionGetString(POSITION_SYMBOL) == m_symbol);
     }

   //--- Hapus entry state di indeks tertentu
   void                     RemoveStateAt(const int idx)
     {
      int total = ArraySize(m_states);
      if(idx < 0 || idx >= total)
         return;
      for(int i = idx; i < total - 1; i++)
         m_states[i] = m_states[i + 1];
      ArrayResize(m_states, total - 1);
     }

   //--- Estimasi risiko uang awal berdasarkan harga entry & SL saat recovery
   double                   EstimateInitialRiskMoney(const double volume,
                                                     const double entryPrice,
                                                     const double slPrice) const
     {
      if(volume <= 0.0 || slPrice <= 0.0)
         return 0.0;

      double tickSize  = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);

      if(tickSize <= 0.0 || tickValue <= 0.0)
         return 0.0;

      return volume * (MathAbs(entryPrice - slPrice) / tickSize) * tickValue;
     }

   //--- Menghitung realized PnL & alasan exit dari histori deal saat posisi tertutup
   void                     QueryClosedPositionNetPnL(const ulong ticket,
                                                      double &outNetPnL,
                                                      string &outCloseReason) const
     {
      outNetPnL      = 0.0;
      outCloseReason = "Closed";
      if(ticket == 0 || !HistorySelectByPosition((long)ticket))
         return;

      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
        {
         ulong dealTicket = HistoryDealGetTicket(i);
         if(dealTicket == 0)
            continue;
         if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != m_symbol)
            continue;

         outNetPnL += HistoryDealGetDouble(dealTicket, DEAL_PROFIT);
         outNetPnL += HistoryDealGetDouble(dealTicket, DEAL_SWAP);
         outNetPnL += HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
         outNetPnL += HistoryDealGetDouble(dealTicket, DEAL_FEE);

         long entryType = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
         if(entryType == DEAL_ENTRY_OUT || entryType == DEAL_ENTRY_OUT_BY)
           {
            long reason = HistoryDealGetInteger(dealTicket, DEAL_REASON);
            if(reason == DEAL_REASON_SL)
               outCloseReason = "SL";
            else if(reason == DEAL_REASON_TP)
               outCloseReason = "TP";
            else if(reason == DEAL_REASON_EXPERT)
               outCloseReason = "EA";
            else if(reason == DEAL_REASON_SO)
               outCloseReason = "StopOut";
            else
               outCloseReason = "Manual/Other";
           }
        }
     }

   //--- Cari tiket posisi yang baru saja dibuka (mendukung Hedging & Netting)
   ulong                    FindNewlyOpenedPositionTicket(const ENUM_SIGNAL_DIR dir) const
     {
      if(m_isNetting)
        {
         if(PositionSelect(m_symbol))
            return (ulong)PositionGetInteger(POSITION_TICKET);
         return 0;
        }

      long targetPosType = (dir == SIGNAL_BUY) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
      ulong latestTicket = 0;
      datetime latestTime = 0;

      int total = PositionsTotal();
      for(int i = total - 1; i >= 0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol)
            continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != m_cfg.magicNumber)
            continue;
         if(PositionGetInteger(POSITION_TYPE) != targetPosType)
            continue;
         if(FindStateIndexByTicket(t) >= 0)
            continue;

         datetime openTm = (datetime)PositionGetInteger(POSITION_TIME);
         if(openTm >= latestTime)
           {
            latestTime   = openTm;
            latestTicket = t;
           }
        }
      return latestTicket;
     }

public:
                            CTradeExecutor(void)
     {
      m_symbol      = "";
      m_isNetting   = false;
      m_fillingMode = ORDER_FILLING_FOK;
      m_notifier    = NULL;
      m_persistence = NULL;
      m_stateDirty  = false;
      ZeroMemory(m_cfg);
      ArrayResize(m_states, 0);
     }

   //--- Menghubungkan service Notifier dan StatePersistence (opsional)
   void                     AttachServices(CNotifier *notifier, CStatePersistence *persistence)
     {
      m_notifier    = notifier;
      m_persistence = persistence;
     }

   //--- Mengecek & mereset flag perubahan state agar Persistence hanya menulis saat perlu
   bool                     ConsumeStateDirty(void)
     {
      bool dirty = m_stateDirty;
      m_stateDirty = false;
      return dirty;
     }

   //--- Mengekspor salinan array m_states[] untuk disimpan ke file persistensi
   void                     ExportStates(SPositionState &outStates[]) const
     {
      int count = ArraySize(m_states);
      ArrayResize(outStates, count);
      for(int i = 0; i < count; i++)
         outStates[i] = m_states[i];
     }

   //--- Inisialisasi CTrade, deteksi Netting/Hedging, Filling Mode & sync posisi
   void                     Init(const string symbol, const SRuntimeConfig &cfg)
     {
      m_symbol = symbol;
      m_cfg    = cfg;

      ENUM_ACCOUNT_MARGIN_MODE marginMode =
         (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
      m_isNetting = (marginMode == ACCOUNT_MARGIN_MODE_RETAIL_NETTING ||
                     marginMode == ACCOUNT_MARGIN_MODE_EXCHANGE);

      m_fillingMode = DetectFillingMode();

      m_trade.SetExpertMagicNumber(m_cfg.magicNumber);
      m_trade.SetDeviationInPoints((ulong)MathMax(0, m_cfg.slippagePoints));
      m_trade.SetTypeFilling(m_fillingMode);
      m_trade.SetAsyncMode(false);
      m_trade.LogLevel(MQLInfoInteger(MQL_OPTIMIZATION) ? LOG_LEVEL_NO : LOG_LEVEL_ERRORS);

      ArrayResize(m_states, 0);
      SyncStatesWithOpenPositions();
     }

   bool                     IsNetting(void) const { return m_isNetting; }
   ENUM_ORDER_TYPE_FILLING  GetFillingMode(void) const { return m_fillingMode; }
   int                      GetActiveStateCount(void) const { return ArraySize(m_states); }

   bool                     GetStateAt(const int idx, SPositionState &outState) const
     {
      if(idx < 0 || idx >= ArraySize(m_states))
         return false;
      outState = m_states[idx];
      return true;
     }

   //--- Memuat state hasil crash recovery (Phase 4) lalu sinkronkan dengan posisi aktual
   void                     LoadStates(const SPositionState &states[])
     {
      int count = ArraySize(states);
      ArrayResize(m_states, count);
      for(int i = 0; i < count; i++)
         m_states[i] = states[i];

      SyncStatesWithOpenPositions();
     }

   //--- Sinkronisasi m_states[] dengan posisi terbuka di terminal
   void                     SyncStatesWithOpenPositions(void)
     {
      // 1. Hapus state yang posisinya sudah tertutup (plus kirim notifikasi Exit jika Live)
      for(int i = ArraySize(m_states) - 1; i >= 0; i--)
        {
         if(!IsTicketStillOpen(m_states[i].ticket))
           {
            if(!MQLInfoInteger(MQL_TESTER) && CheckPointer(m_notifier) != POINTER_INVALID)
              {
               double netPnL = 0.0;
               string closeReason = "Closed";
               QueryClosedPositionNetPnL(m_states[i].ticket, netPnL, closeReason);
               double rMult = (m_states[i].initialRiskMoney > 0.0)
                              ? (netPnL / m_states[i].initialRiskMoney)
                              : 0.0;
               m_notifier.NotifyExit(m_states[i].ticket, closeReason, netPnL, rMult);
              }
            RemoveStateAt(i);
            m_stateDirty = true;
           }
        }

      // 2. Daftarkan posisi terbuka milik EA yang belum ada di m_states[]
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      int posTotal = PositionsTotal();

      for(int i = 0; i < posTotal; i++)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !IsOwnPosition(ticket))
            continue;
         if(FindStateIndexByTicket(ticket) >= 0)
            continue;

         long posType    = PositionGetInteger(POSITION_TYPE);
         double entry    = PositionGetDouble(POSITION_PRICE_OPEN);
         double sl       = PositionGetDouble(POSITION_SL);
         double vol      = PositionGetDouble(POSITION_VOLUME);
         datetime openTm = (datetime)PositionGetInteger(POSITION_TIME);

         SPositionState st;
         ZeroMemory(st);
         st.ticket            = ticket;
         st.direction         = (posType == POSITION_TYPE_BUY) ? SIGNAL_BUY : SIGNAL_SELL;
         st.entryPrice        = entry;
         st.initialSL         = sl;
         st.ratchetSL         = sl;
         st.lastNotifiedSL    = sl;
         st.initialRiskPoints = (point > 0.0 && sl > 0.0) ? MathAbs(entry - sl) / point : 0.0;
         st.initialRiskMoney  = EstimateInitialRiskMoney(vol, entry, sl);
         st.partialDone       = false;
         st.trailRetryPending = false;
         st.layerIndex        = 1;
         st.openTime          = openTm;

         if(CheckPointer(m_persistence) != POINTER_INVALID)
            m_persistence.EnrichFromHistory(m_symbol, st);

         int sz = ArraySize(m_states);
         ArrayResize(m_states, sz + 1);
         m_states[sz] = st;
         m_stateDirty = true;
        }
     }

   //--- Menghitung jumlah layer aktif dan arah dominan posisi terbuka
   int                      GetActiveExposure(ENUM_SIGNAL_DIR &outDir) const
     {
      outDir = SIGNAL_NONE;
      int count = ArraySize(m_states);
      if(count == 0)
         return 0;

      outDir = m_states[0].direction;
      if(m_isNetting)
         return MathMax(1, m_states[0].layerIndex);

      return count;
     }

   //--- Menutup semua posisi milik simbol & magic number ini (Emergency / Reverse)
   bool                     CloseAllPositions(const string reason)
     {
      bool allClosed = true;
      int posTotal   = PositionsTotal();

      for(int i = posTotal - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !IsOwnPosition(ticket))
            continue;

         if(!m_trade.PositionClose(ticket))
           {
            allClosed = false;
            if(!MQLInfoInteger(MQL_OPTIMIZATION))
               PrintFormat("[EXECUTOR ERROR] Gagal close posisi #%I64u (%s): ret=%u (%s)",
                           ticket, reason, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
           }
         else
           {
            if(!MQLInfoInteger(MQL_OPTIMIZATION))
               PrintFormat("[EXECUTOR CLOSE] Posisi #%I64u ditutup (%s)", ticket, reason);
           }
        }

      SyncStatesWithOpenPositions();
      return allClosed;
     }

   //--- Memproses sinyal entry valid: cek Overlap, sizing RiskManager, lalu eksekusi order
   bool                     ProcessEntrySignal(const SSignalInfo &sig,
                                               const CRiskManager &riskMgr,
                                               string &outExecLog)
     {
      outExecLog = "";
      if(!sig.isValid || sig.direction == SIGNAL_NONE)
        {
         outExecLog = "Sinyal tidak valid: " + sig.rejectReason;
         return false;
        }

      SyncStatesWithOpenPositions();

      ENUM_SIGNAL_DIR activeDir = SIGNAL_NONE;
      int activeLayers = GetActiveExposure(activeDir);

      // Evaluasi aturan Overlap posisi multi-hari
      if(activeLayers > 0)
        {
         if(m_cfg.overlapMode == OVERLAP_IGNORE)
           {
            outExecLog = StringFormat("Skip sinyal (%s): posisi masih aktif (OVERLAP_IGNORE)",
                                      (sig.direction == SIGNAL_BUY ? "BUY" : "SELL"));
            return false;
           }

         if(m_cfg.overlapMode == OVERLAP_CLOSE_REVERSE)
           {
            if(activeDir == sig.direction)
              {
               outExecLog = "Skip sinyal: arah sama dengan posisi aktif (OVERLAP_CLOSE_REVERSE)";
               return false;
              }
            // Q4: Tutup penuh posisi lama dulu sebelum buka arah baru
            if(!CloseAllPositions("Overlap Close & Reverse"))
              {
               outExecLog = "Gagal menutup posisi lama sebelum reverse; entry dibatalkan";
               return false;
              }
           }
         else if(m_cfg.overlapMode == OVERLAP_PYRAMID)
           {
            // Q10: Hanya izinkan tambah posisi searah
            if(activeDir != sig.direction)
              {
               outExecLog = "Skip sinyal berlawanan arah pada mode OVERLAP_PYRAMID";
               return false;
              }
            if(activeLayers >= m_cfg.maxOpenPositions)
              {
               outExecLog = StringFormat("Skip pyramid: mencapai MaxOpenPositions=%d", m_cfg.maxOpenPositions);
               return false;
              }
           }
        }

      // Bangun rencana risiko dan validasi SL/Spread/Margin
      SRiskPlan plan;
      if(!riskMgr.BuildRiskPlan(sig, plan))
        {
         outExecLog = "Ditolak RiskManager: " + plan.rejectReason;
         if(CheckPointer(m_notifier) != POINTER_INVALID)
            m_notifier.NotifySkip(outExecLog);
         return false;
        }

      // Simpan state sebelumnya jika sedang melakukan Netting Pyramid
      bool isNettingPyramid = (m_isNetting && ArraySize(m_states) > 0);
      double prevRatchetSL  = isNettingPyramid ? m_states[0].ratchetSL : 0.0;
      int    prevLayers     = isNettingPyramid ? m_states[0].layerIndex : 0;

      bool sent = false;
      if(sig.direction == SIGNAL_BUY)
         sent = m_trade.Buy(plan.lotSize, m_symbol, 0.0, plan.stopLoss, plan.takeProfit, m_cfg.tradeComment);
      else
         sent = m_trade.Sell(plan.lotSize, m_symbol, 0.0, plan.stopLoss, plan.takeProfit, m_cfg.tradeComment);

      uint retcode = m_trade.ResultRetcode();
      if(!sent || (retcode != TRADE_RETCODE_DONE && retcode != TRADE_RETCODE_DONE_PARTIAL))
        {
         outExecLog = StringFormat("Eksekusi gagal: ret=%u (%s)", retcode, m_trade.ResultRetcodeDescription());
         if(CheckPointer(m_notifier) != POINTER_INVALID)
            m_notifier.NotifyError(outExecLog);
         return false;
        }

      double actualEntry = m_trade.ResultPrice();
      if(actualEntry <= 0.0)
         actualEntry = plan.entryPrice;

      ulong posTicket = FindNewlyOpenedPositionTicket(sig.direction);

      if(isNettingPyramid && posTicket > 0 && PositionSelectByTicket(posTicket))
        {
         // Q4: Pada Netting Pyramid, sinkronkan SL agregat ke level CE paling protektif
         double mergedSL = plan.stopLoss;
         if(prevRatchetSL > 0.0)
           {
            mergedSL = (sig.direction == SIGNAL_BUY)
                       ? MathMax(prevRatchetSL, plan.stopLoss)
                       : MathMin(prevRatchetSL, plan.stopLoss);
           }

         double curBrokerSL = PositionGetDouble(POSITION_SL);
         double curBrokerTP = PositionGetDouble(POSITION_TP);
         double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
         double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
         string modErr = "";

         if(riskMgr.CanModifySL(sig.direction, curBrokerSL, mergedSL, bid, ask, modErr))
            m_trade.PositionModify(posTicket, mergedSL, curBrokerTP);

         m_states[0].ticket            = posTicket;
         m_states[0].entryPrice        = PositionGetDouble(POSITION_PRICE_OPEN);
         m_states[0].ratchetSL         = mergedSL;
         m_states[0].initialRiskMoney += plan.actualRiskMoney;
         m_states[0].layerIndex        = prevLayers + 1;
         m_states[0].trailRetryPending = false;
        }
      else
        {
         SPositionState st;
         ZeroMemory(st);
         st.ticket            = posTicket;
         st.direction         = sig.direction;
         st.entryPrice        = actualEntry;
         st.initialSL         = plan.stopLoss;
         st.initialRiskMoney  = plan.actualRiskMoney;
         st.initialRiskPoints = plan.slDistancePoints;
         st.ratchetSL         = plan.stopLoss;
         st.lastNotifiedSL    = plan.stopLoss;
         st.partialDone       = false;
         st.trailRetryPending = false;
         st.layerIndex        = 1;
         st.openTime          = TimeCurrent();

         int sz = ArraySize(m_states);
         ArrayResize(m_states, sz + 1);
         m_states[sz] = st;
        }

      m_stateDirty = true;

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      outExecLog = StringFormat("ENTRY %s OK | Ticket=#%I64u | Lot=%.2f | Entry=%.*f | SL=%.*f | TP=%.*f | Risk=$%.2f | Spread=%.1f pts",
                                (sig.direction == SIGNAL_BUY ? "BUY" : "SELL"),
                                posTicket,
                                plan.lotSize,
                                digits, actualEntry,
                                digits, plan.stopLoss,
                                digits, plan.takeProfit,
                                plan.actualRiskMoney,
                                plan.spreadPoints);

      if(CheckPointer(m_notifier) != POINTER_INVALID)
         m_notifier.NotifyEntry(outExecLog);

      return true;
     }

   //--- Mengelola posisi aktif: Partial Close Hybrid (TP1) & Trailing Chandelier Exit
   void                     ManageOpenPositions(const CIndicators &indicators,
                                                const CRiskManager &riskMgr,
                                                const bool isNewBar)
     {
      SyncStatesWithOpenPositions();
      int total = ArraySize(m_states);
      if(total == 0)
         return;

      double ask   = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid   = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      if(ask <= 0.0 || bid <= 0.0 || point <= 0.0)
         return;

      bool needTrailEval = (m_cfg.exitMode != EXIT_FIXED_RR) &&
                           (isNewBar || m_cfg.trailingFrequency == TRAIL_ON_TICK);

      // Cek juga apakah ada posisi dengan trailRetryPending
      if(!needTrailEval && m_cfg.exitMode != EXIT_FIXED_RR)
        {
         for(int k = 0; k < total; k++)
           {
            if(m_states[k].trailRetryPending)
              {
               needTrailEval = true;
               break;
              }
           }
        }

      double ceLong  = 0.0;
      double ceShort = 0.0;
      bool hasCE     = false;
      if(needTrailEval)
         hasCE = indicators.GetChandelierForTrailing(m_cfg.trailingFrequency, ceLong, ceShort);

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);

      for(int i = 0; i < total; i++)
        {
         ulong ticket = m_states[i].ticket;
         if(!PositionSelectByTicket(ticket))
            continue;

         ENUM_SIGNAL_DIR dir = m_states[i].direction;
         double curSL        = PositionGetDouble(POSITION_SL);
         double curTP        = PositionGetDouble(POSITION_TP);
         double curVol       = PositionGetDouble(POSITION_VOLUME);

         //--------------------------------------------------------------
         // A. EXIT_HYBRID: Partial Close di TP1
         //--------------------------------------------------------------
         if(m_cfg.exitMode == EXIT_HYBRID && !m_states[i].partialDone)
           {
            double riskDistPrice = MathAbs(m_states[i].entryPrice - m_states[i].initialSL);
            if(riskDistPrice <= 0.0 && m_states[i].initialRiskPoints > 0.0)
               riskDistPrice = m_states[i].initialRiskPoints * point;

            if(riskDistPrice > 0.0)
              {
               double tp1Price = (dir == SIGNAL_BUY)
                                 ? (m_states[i].entryPrice + riskDistPrice * m_cfg.hybridTP1_RR)
                                 : (m_states[i].entryPrice - riskDistPrice * m_cfg.hybridTP1_RR);

               bool hitTP1 = (dir == SIGNAL_BUY) ? (bid >= tp1Price) : (ask <= tp1Price);
               if(hitTP1)
                 {
                  double closeLot = 0.0;
                  string partReason = "";
                  if(riskMgr.CalculatePartialCloseLot(curVol, closeLot, partReason))
                    {
                     bool partOK = m_isNetting
                                   ? m_trade.PositionClosePartial(m_symbol, closeLot)
                                   : m_trade.PositionClosePartial(ticket, closeLot);

                     if(partOK)
                       {
                        m_states[i].partialDone = true;
                        m_stateDirty = true;
                        if(!MQLInfoInteger(MQL_OPTIMIZATION))
                           PrintFormat("[HYBRID TP1] Posisi #%I64u partial close %.2f lot di TP1=%.*f",
                                       ticket, closeLot, digits, tp1Price);

                        if(CheckPointer(m_notifier) != POINTER_INVALID)
                           m_notifier.NotifyPartialClose(ticket, closeLot, tp1Price);

                        // Opsional geser SL ke Breakeven jika CE masih di bawah/atas Entry
                        if(m_cfg.hybridMoveBE)
                          {
                           double beSL = riskMgr.NormalizePrice(m_states[i].entryPrice);
                           m_states[i].ratchetSL = indicators.ComputeRatchetSL(dir, m_states[i].ratchetSL, beSL);
                           m_states[i].trailRetryPending = true;
                          }
                       }
                     else if(!MQLInfoInteger(MQL_OPTIMIZATION))
                       {
                        PrintFormat("[HYBRID TP1 ERROR] Gagal partial close #%I64u: ret=%u (%s)",
                                    ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
                       }
                    }
                  else
                    {
                     // Q9: Lot tidak bisa dipecah >= VolMin -> tandai selesai & lanjut trailing 100%
                     m_states[i].partialDone = true;
                     m_stateDirty = true;
                     if(!MQLInfoInteger(MQL_OPTIMIZATION))
                        PrintFormat("[HYBRID TP1 INFO] #%I64u: %s", ticket, partReason);
                    }
                 }
              }
           }

         //--------------------------------------------------------------
         // B. Trailing Stop Chandelier Exit (EXIT_TRAILING_CE & EXIT_HYBRID)
         //--------------------------------------------------------------
         if(m_cfg.exitMode == EXIT_FIXED_RR)
            continue;

         if(!(isNewBar || m_cfg.trailingFrequency == TRAIL_ON_TICK || m_states[i].trailRetryPending))
            continue;

         // Hitung ratchet terbaru dari nilai CE (jika tersedia)
         double bestKnownSL = indicators.ComputeRatchetSL(dir, curSL, m_states[i].ratchetSL);
         double targetSL    = bestKnownSL;

         if(hasCE)
           {
            double candidateCE = (dir == SIGNAL_BUY) ? ceLong : ceShort;
            targetSL = indicators.ComputeRatchetSL(dir, bestKnownSL, candidateCE);
           }

         targetSL = riskMgr.NormalizePrice(targetSL);
         m_states[i].ratchetSL = targetSL;

         if(targetSL <= 0.0)
            continue;

         // Cek apakah targetSL benar-benar lebih protektif daripada SL saat ini di broker
         double tickSize = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
         double minStep  = (tickSize > 0.0) ? tickSize : point;
         bool isMoreProtective = false;

         if(curSL <= 0.0)
            isMoreProtective = true;
         else if(dir == SIGNAL_BUY && (targetSL - curSL) >= minStep * 0.5)
            isMoreProtective = true;
         else if(dir == SIGNAL_SELL && (curSL - targetSL) >= minStep * 0.5)
            isMoreProtective = true;

         if(!isMoreProtective)
           {
            m_states[i].trailRetryPending = false;
            continue;
           }

         string modReason = "";
         if(riskMgr.CanModifySL(dir, curSL, targetSL, bid, ask, modReason))
           {
            if(m_trade.PositionModify(ticket, targetSL, curTP))
              {
               m_states[i].trailRetryPending = false;
               m_stateDirty = true;

               if(!MQLInfoInteger(MQL_OPTIMIZATION))
                  PrintFormat("[TRAILING CE] Posisi #%I64u SL diperbarui: %.*f -> %.*f",
                              ticket, digits, curSL, digits, targetSL);

               // Kirim notifikasi Trailing jika pergeseran kumulatif >= telegramTrailMinR
               if(CheckPointer(m_notifier) != POINTER_INVALID)
                 {
                  if(m_states[i].lastNotifiedSL <= 0.0)
                     m_states[i].lastNotifiedSL = curSL;

                  double riskDist = MathAbs(m_states[i].entryPrice - m_states[i].initialSL);
                  if(riskDist <= 0.0 && m_states[i].initialRiskPoints > 0.0)
                     riskDist = m_states[i].initialRiskPoints * point;

                  if(riskDist > 0.0 && m_states[i].lastNotifiedSL > 0.0)
                    {
                     double shiftR = MathAbs(targetSL - m_states[i].lastNotifiedSL) / riskDist;
                     if(shiftR >= m_cfg.telegramTrailMinR)
                       {
                        m_notifier.NotifyTrailingSL(ticket, m_states[i].lastNotifiedSL, targetSL, shiftR);
                        m_states[i].lastNotifiedSL = targetSL;
                       }
                    }
                 }
              }
            else
              {
               // Q7: Silent retry pada bar/tick berikutnya tanpa spam log error rollover
               m_states[i].trailRetryPending = true;
              }
           }
         else
           {
            // Q7: Jika terblokir FreezeLevel/StopsLevel, tandai retry untuk dicoba lagi otomatis
            m_states[i].trailRetryPending = true;
           }
        }
     }
  };

#endif // __NYOPEN_EMA_CE_TRADE_EXECUTOR_MQH__
//+------------------------------------------------------------------+
