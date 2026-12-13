//+------------------------------------------------------------------+
//|                                             StatePersistence.mqh |
//|   Persistensi State Posisi & Crash Recovery (Live vs Tester)     |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_STATE_PERSISTENCE_MQH__
#define __NYOPEN_EMA_CE_STATE_PERSISTENCE_MQH__

#include "Types.mqh"

//+------------------------------------------------------------------+
//| Kelas CStatePersistence: Menyimpan & Memulihkan State EA         |
//+------------------------------------------------------------------+
class CStatePersistence
  {
private:
   string            m_fileName;
   bool              m_isTester;

   //--- Membersihkan nama simbol agar aman sebagai nama file OS
   string            SanitizeSymbol(const string sym) const
     {
      string out = "";
      int len = StringLen(sym);
      for(int i = 0; i < len; i++)
        {
         ushort ch = StringGetCharacter(sym, i);
         bool isAlphaNum = ((ch >= '0' && ch <= '9') ||
                            (ch >= 'A' && ch <= 'Z') ||
                            (ch >= 'a' && ch <= 'z') ||
                            ch == '_' || ch == '-');
         out += isAlphaNum ? ShortToString(ch) : "_";
        }
      return out;
     }

public:
                     CStatePersistence(void)
     {
      m_fileName = "";
      m_isTester = false;
     }

   //--- Inisialisasi path file persistensi (Q6: nonaktif saat Strategy Tester)
   void              Init(const string symbol, const ulong magic)
     {
      m_isTester = (bool)MQLInfoInteger(MQL_TESTER);
      m_fileName = StringFormat("NYOpen_EMA_CE_%s_%I64u.dat",
                                SanitizeSymbol(symbol),
                                magic);
     }

   string            GetFileName(void) const { return m_fileName; }

   //--- Menyimpan daftar state posisi & status pause ke MQL5\Files\
   bool              Save(const SPositionState &states[], const bool isPaused) const
     {
      if(m_isTester || m_fileName == "")
         return true; // No-op di Strategy Tester

      int handle = FileOpen(m_fileName, FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(handle == INVALID_HANDLE)
        {
         PrintFormat("[PERSISTENCE ERROR] Gagal membuka file untuk menulis (%s), err=%d",
                     m_fileName, GetLastError());
         return false;
        }

      // Header versi format dan status pause EA
      FileWriteString(handle, StringFormat("V1;paused=%d\n", (isPaused ? 1 : 0)));

      int total = ArraySize(states);
      for(int i = 0; i < total; i++)
        {
         string line = StringFormat("%I64u;%d;%.8f;%.8f;%.4f;%.2f;%.8f;%.8f;%d;%d;%I64d\n",
                                    states[i].ticket,
                                    (int)states[i].direction,
                                    states[i].entryPrice,
                                    states[i].initialSL,
                                    states[i].initialRiskMoney,
                                    states[i].initialRiskPoints,
                                    states[i].ratchetSL,
                                    states[i].lastNotifiedSL,
                                    (states[i].partialDone ? 1 : 0),
                                    states[i].layerIndex,
                                    (long)states[i].openTime);
         FileWriteString(handle, line);
        }

      FileClose(handle);
      return true;
     }

   //--- Memuat state posisi & status pause saat OnInit() (crash recovery)
   bool              Load(SPositionState &outStates[], bool &outIsPaused) const
     {
      ArrayResize(outStates, 0);
      outIsPaused = false;

      if(m_isTester || m_fileName == "")
         return false;

      if(!FileIsExist(m_fileName))
         return false;

      int handle = FileOpen(m_fileName, FILE_READ | FILE_TXT | FILE_ANSI);
      if(handle == INVALID_HANDLE)
        {
         PrintFormat("[PERSISTENCE ERROR] Gagal membuka file untuk membaca (%s), err=%d",
                     m_fileName, GetLastError());
         return false;
        }

      bool isFirstLine = true;
      while(!FileIsEnding(handle))
        {
         string line = FileReadString(handle);
         StringTrimRight(line);
         StringTrimLeft(line);
         if(line == "")
            continue;

         string parts[];
         int n = StringSplit(line, ';', parts);

         if(isFirstLine)
           {
            isFirstLine = false;
            if(n >= 2 && parts[0] == "V1")
              {
               outIsPaused = (parts[1] == "paused=1");
               continue;
              }
           }

         if(n < 11)
            continue;

         SPositionState st;
         ZeroMemory(st);
         st.ticket            = (ulong)StringToInteger(parts[0]);
         st.direction         = (ENUM_SIGNAL_DIR)StringToInteger(parts[1]);
         st.entryPrice        = StringToDouble(parts[2]);
         st.initialSL         = StringToDouble(parts[3]);
         st.initialRiskMoney  = StringToDouble(parts[4]);
         st.initialRiskPoints = StringToDouble(parts[5]);
         st.ratchetSL         = StringToDouble(parts[6]);
         st.lastNotifiedSL    = StringToDouble(parts[7]);
         st.partialDone       = (StringToInteger(parts[8]) != 0);
         st.layerIndex        = (int)StringToInteger(parts[9]);
         st.openTime          = (datetime)StringToInteger(parts[10]);
         st.trailRetryPending = false;

         if(st.ticket == 0)
            continue;

         int sz = ArraySize(outStates);
         ArrayResize(outStates, sz + 1);
         outStates[sz] = st;
        }

      FileClose(handle);
      return true;
     }

   //--- Fallback recovery dari histori deal jika file .dat hilang/belum sinkron
   void              EnrichFromHistory(const string symbol, SPositionState &st) const
     {
      if(st.ticket == 0 || !PositionSelectByTicket(st.ticket))
         return;

      long posId = PositionGetInteger(POSITION_IDENTIFIER);
      if(posId <= 0)
         return;

      if(!HistorySelectByPosition(posId))
         return;

      int deals = HistoryDealsTotal();
      int inDeals = 0;
      for(int i = 0; i < deals; i++)
        {
         ulong dealTicket = HistoryDealGetTicket(i);
         if(dealTicket == 0)
            continue;
         if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != symbol)
            continue;

         long entryType = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
         if(entryType == DEAL_ENTRY_IN)
            inDeals++;
         else if(entryType == DEAL_ENTRY_OUT || entryType == DEAL_ENTRY_OUT_BY)
            st.partialDone = true; // Mencegah double partial close saat EXIT_HYBRID
        }

      if(inDeals > st.layerIndex)
         st.layerIndex = inDeals;
     }
  };

#endif // __NYOPEN_EMA_CE_STATE_PERSISTENCE_MQH__
//+------------------------------------------------------------------+
