//+------------------------------------------------------------------+
//|                                                       TimeNY.mqh |
//|     Konversi Waktu Server <-> UTC <-> New York (ET) & DST Engine |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_TIME_NY_MQH__
#define __NYOPEN_EMA_CE_TIME_NY_MQH__

#include "Types.mqh"

//+------------------------------------------------------------------+
//| Kelas CTimeNY: Menangani konversi waktu Live & Strategy Tester   |
//+------------------------------------------------------------------+
class CTimeNY
  {
private:
   ENUM_TIME_MODE    m_timeMode;
   int               m_brokerWinterGMTOffsetSec;
   ENUM_DST_RULE     m_brokerDSTRule;
   int               m_sessionHourNY;
   int               m_sessionMinNY;
   int               m_maxSignalDelaySec;
   bool              m_tradeWeekends;

   bool              m_isTester;
   bool              m_hasCachedLiveOffset;
   int               m_cachedLiveOffsetSec;
   datetime          m_lastOffsetRefresh;

   //--- Menghitung jumlah hari pada bulan tertentu (mendukung tahun kabisat)
   int               DaysInMonth(const int year, const int month) const
     {
      switch(month)
        {
         case 1: case 3: case 5: case 7: case 8: case 10: case 12:
            return 31;
         case 4: case 6: case 9: case 11:
            return 30;
         case 2:
            if((year % 4 == 0 && year % 100 != 0) || (year % 400 == 0))
               return 29;
            return 28;
         default:
            return 30;
        }
     }

   //--- Membuat datetime UTC dari komponen tanggal & jam
   datetime          MakeDateTime(const int year, const int month, const int day,
                                  const int hour, const int min, const int sec) const
     {
      MqlDateTime dt;
      ZeroMemory(dt);
      dt.year = year;
      dt.mon  = month;
      dt.day  = day;
      dt.hour = hour;
      dt.min  = min;
      dt.sec  = sec;
      return StructToTime(dt);
     }

public:
                     CTimeNY(void)
     {
      m_timeMode                 = TIME_AUTO_LIVE_MANUAL_TESTER;
      m_brokerWinterGMTOffsetSec = 2 * 3600;
      m_brokerDSTRule            = DST_US;
      m_sessionHourNY            = 9;
      m_sessionMinNY             = 30;
      m_maxSignalDelaySec        = 120;
      m_tradeWeekends            = false;
      m_isTester                 = false;
      m_hasCachedLiveOffset      = false;
      m_cachedLiveOffsetSec      = 2 * 3600;
      m_lastOffsetRefresh        = 0;
     }

   //--- Inisialisasi engine waktu dari SRuntimeConfig
   void              Init(const SRuntimeConfig &cfg)
     {
      m_timeMode                 = cfg.timeMode;
      m_brokerWinterGMTOffsetSec = cfg.brokerWinterGMTOffset * 3600;
      m_brokerDSTRule            = cfg.brokerDSTRule;
      m_sessionHourNY            = cfg.sessionHourNY;
      m_sessionMinNY             = cfg.sessionMinuteNY;
      m_maxSignalDelaySec        = cfg.maxSignalDelaySec;
      m_tradeWeekends            = cfg.tradeWeekends;

      m_isTester                 = (bool)MQLInfoInteger(MQL_TESTER);
      m_hasCachedLiveOffset      = false;
      m_cachedLiveOffsetSec      = m_brokerWinterGMTOffsetSec;
      m_lastOffsetRefresh        = 0;
     }

   //--- Mengembalikan apakah berjalan di Strategy Tester
   bool              IsTester(void) const { return m_isTester; }

   //--- Memperbarui cache offset Live (hanya saat Live & hari kerja untuk cegah weekend freeze)
   void              RefreshLiveOffset(void)
     {
      if(m_isTester || m_timeMode != TIME_AUTO_LIVE_MANUAL_TESTER)
         return;

      datetime cur = TimeCurrent();
      datetime gmt = TimeGMT();
      if(cur <= 0 || gmt <= 0)
         return;

      // Hindari pembaruan berulang terlalu sering (cukup per 60 detik jika sudah punya cache)
      if(m_hasCachedLiveOffset && (cur - m_lastOffsetRefresh) < 60 && (cur - m_lastOffsetRefresh) >= 0)
         return;

      // Cek hari kerja (Senin=1 .. Jumat=5) pada server time untuk menghindari weekend freeze
      MqlDateTime dtCur;
      TimeToStruct(cur, dtCur);
      if(dtCur.day_of_week == 0 || dtCur.day_of_week == 6)
         return;

      long rawDiff = (long)cur - (long)gmt;
      // Validasi kewajaran offset broker (-14 jam s/d +14 jam)
      if(rawDiff < -14 * 3600 || rawDiff > 14 * 3600)
         return;

      // Bulatkan ke kelipatan 30 menit (1800 detik) untuk menghilangkan jitter beberapa detik
      int roundedOffset = (int)(MathRound((double)rawDiff / 1800.0) * 1800.0);

      m_cachedLiveOffsetSec = roundedOffset;
      m_hasCachedLiveOffset = true;
      m_lastOffsetRefresh   = cur;
     }

   //--- Menghitung tanggal hari Minggu ke-N (nth >= 1) pada bulan & tahun tertentu
   int               GetNthSundayDay(const int year, const int month, const int nth) const
     {
      MqlDateTime dt;
      ZeroMemory(dt);
      dt.year = year;
      dt.mon  = month;
      dt.day  = 1;

      // StructToTime tidak mengisi day_of_week, wajib konversi balik via TimeToStruct
      datetime firstDay = StructToTime(dt);
      TimeToStruct(firstDay, dt);

      int offsetToFirstSunday = (7 - dt.day_of_week) % 7;
      int firstSundayDay      = 1 + offsetToFirstSunday;
      return firstSundayDay + (nth - 1) * 7;
     }

   //--- Menghitung tanggal hari Minggu terakhir pada bulan & tahun tertentu
   int               GetLastSundayDay(const int year, const int month) const
     {
      int lastDay = DaysInMonth(year, month);
      MqlDateTime dt;
      ZeroMemory(dt);
      dt.year = year;
      dt.mon  = month;
      dt.day  = lastDay;

      // StructToTime tidak mengisi day_of_week, wajib konversi balik via TimeToStruct
      datetime endOfMonth = StructToTime(dt);
      TimeToStruct(endOfMonth, dt);

      return lastDay - dt.day_of_week;
     }

   //--- Cek apakah waktu UTC berada pada periode US DST (EDT = UTC-4)
   //    Mulai: Minggu ke-2 Maret pukul 07:00 UTC (02:00 EST)
   //    Akhir: Minggu ke-1 November pukul 06:00 UTC (02:00 EDT)
   bool              IsUSDST_UTC(const datetime utcTime) const
     {
      MqlDateTime dt;
      TimeToStruct(utcTime, dt);

      int dstStartDay = GetNthSundayDay(dt.year, 3, 2);
      int dstEndDay   = GetNthSundayDay(dt.year, 11, 1);

      datetime dstStartUTC = MakeDateTime(dt.year, 3, dstStartDay, 7, 0, 0);
      datetime dstEndUTC   = MakeDateTime(dt.year, 11, dstEndDay, 6, 0, 0);

      return (utcTime >= dstStartUTC && utcTime < dstEndUTC);
     }

   //--- Cek apakah waktu UTC berada pada periode EU DST (CEST/EEST)
   //    Mulai: Minggu terakhir Maret pukul 01:00 UTC
   //    Akhir: Minggu terakhir Oktober pukul 01:00 UTC
   bool              IsEUDST_UTC(const datetime utcTime) const
     {
      MqlDateTime dt;
      TimeToStruct(utcTime, dt);

      int dstStartDay = GetLastSundayDay(dt.year, 3);
      int dstEndDay   = GetLastSundayDay(dt.year, 10);

      datetime dstStartUTC = MakeDateTime(dt.year, 3, dstStartDay, 1, 0, 0);
      datetime dstEndUTC   = MakeDateTime(dt.year, 10, dstEndDay, 1, 0, 0);

      return (utcTime >= dstStartUTC && utcTime < dstEndUTC);
     }

   //--- Cek apakah server broker sedang berada di periode DST sesuai aturan yang dipilih
   bool              IsBrokerDST(const datetime approxUTC, const ENUM_DST_RULE rule) const
     {
      switch(rule)
        {
         case DST_US:   return IsUSDST_UTC(approxUTC);
         case DST_EU:   return IsEUDST_UTC(approxUTC);
         case DST_NONE:
         default:       return false;
        }
     }

   //--- Mengembalikan offset aktif server terhadap UTC (dalam detik)
   int               GetEffectiveServerOffsetSec(const datetime serverTime) const
     {
      if(!m_isTester && m_timeMode == TIME_AUTO_LIVE_MANUAL_TESTER && m_hasCachedLiveOffset)
         return m_cachedLiveOffsetSec;

      datetime approxUTC = serverTime - m_brokerWinterGMTOffsetSec;
      int dstAdd = IsBrokerDST(approxUTC, m_brokerDSTRule) ? 3600 : 0;
      return m_brokerWinterGMTOffsetSec + dstAdd;
     }

   //--- Konversi Server Time -> UTC
   datetime          ServerToUTC(const datetime serverTime) const
     {
      return serverTime - GetEffectiveServerOffsetSec(serverTime);
     }

   //--- Konversi UTC -> America/New_York (ET)
   datetime          UTCToNY(const datetime utcTime) const
     {
      int nyOffsetSec = IsUSDST_UTC(utcTime) ? (-4 * 3600) : (-5 * 3600);
      return utcTime + nyOffsetSec;
     }

   //--- Konversi Server Time -> America/New_York (ET)
   datetime          ServerToNY(const datetime serverTime) const
     {
      return UTCToNY(ServerToUTC(serverTime));
     }

   //--- Mengembalikan label zona waktu NY aktif ("EDT (UTC-4)" atau "EST (UTC-5)")
   string            GetNYTimezoneLabel(const datetime serverTime) const
     {
      datetime utcTime = ServerToUTC(serverTime);
      return IsUSDST_UTC(utcTime) ? "EDT (UTC-4)" : "EST (UTC-5)";
     }

   //--- Validasi apakah bar shift=1 adalah candle target 09:30 ET dan masih dalam toleransi delay
   bool              IsTargetSessionBar(const datetime barOpenServer,
                                          const datetime currentServer,
                                          const int barDurationSec,
                                          string &outReason) const
     {
      outReason = "";
      if(barOpenServer <= 0)
        {
         outReason = "Timestamp bar tidak valid";
         return false;
        }

      datetime nyBarTime = ServerToNY(barOpenServer);
      MqlDateTime dtNY;
      TimeToStruct(nyBarTime, dtNY);

      // Cek filter akhir pekan berdasarkan waktu New York
      if(!m_tradeWeekends && (dtNY.day_of_week == 0 || dtNY.day_of_week == 6))
        {
         outReason = "Akhir pekan (InpTradeWeekends=false)";
         return false;
        }

      // Exact match jam dan menit pembukaan bar NY (default 09:30 ET)
      if(dtNY.hour != m_sessionHourNY || dtNY.min != m_sessionMinNY)
        {
         outReason = StringFormat("Bukan bar target (%02d:%02d ET != %02d:%02d ET)",
                                  dtNY.hour, dtNY.min, m_sessionHourNY, m_sessionMinNY);
         return false;
        }

      // Cek toleransi keterlambatan terhadap waktu close bar (misal 09:35:00 ET)
      datetime expectedCloseServer = barOpenServer + barDurationSec;
      long delaySec = (long)currentServer - (long)expectedCloseServer;

      if(delaySec < 0)
        {
         outReason = StringFormat("Bar belum close (delay=%I64d dtk)", delaySec);
         return false;
        }

      if(m_maxSignalDelaySec > 0 && delaySec > m_maxSignalDelaySec)
        {
         outReason = StringFormat("Terlambat %I64d dtk melebihi batas %d dtk (gap/restart)",
                                  delaySec, m_maxSignalDelaySec);
         return false;
        }

      return true;
     }

   //--- Format ringkasan waktu untuk logging & Dashboard
   string            FormatTimeDebug(const datetime serverTime) const
     {
      datetime utcTime = ServerToUTC(serverTime);
      datetime nyTime  = UTCToNY(utcTime);
      int offsetSec    = GetEffectiveServerOffsetSec(serverTime);
      double offsetHrs = (double)offsetSec / 3600.0;

      string modeLabel = (!m_isTester && m_timeMode == TIME_AUTO_LIVE_MANUAL_TESTER)
                         ? (m_hasCachedLiveOffset ? "AutoLive" : "AutoFallback")
                         : (m_isTester ? "ManualTester" : "ManualLive");

      return StringFormat("Server=%s (GMT%+.1f, %s) | UTC=%s | NY=%s %s",
                          TimeToString(serverTime, TIME_DATE | TIME_MINUTES | TIME_SECONDS),
                          offsetHrs,
                          modeLabel,
                          TimeToString(utcTime, TIME_DATE | TIME_MINUTES | TIME_SECONDS),
                          TimeToString(nyTime, TIME_DATE | TIME_MINUTES | TIME_SECONDS),
                          GetNYTimezoneLabel(serverTime));
     }

   //--- Self-test deterministik aturan DST & konversi 09:30 ET (tidak mengubah state runtime)
   bool              RunSelfTest(void) const
     {
      int passed = 0;
      int failed = 0;

      // 1. US DST Start 2025: 9 Maret 2025 07:00 UTC
      if(!IsUSDST_UTC(D'2025.03.09 06:59:59') && IsUSDST_UTC(D'2025.03.09 07:00:00'))
         passed++;
      else
        {
         Print("[TimeNY SelfTest FAIL] Transisi US DST Start 2025 tidak akurat");
         failed++;
        }

      // 2. US DST End 2025: 2 November 2025 06:00 UTC
      if(IsUSDST_UTC(D'2025.11.02 05:59:59') && !IsUSDST_UTC(D'2025.11.02 06:00:00'))
         passed++;
      else
        {
         Print("[TimeNY SelfTest FAIL] Transisi US DST End 2025 tidak akurat");
         failed++;
        }

      // 3. EU DST Start & End 2025: 30 Maret 01:00 UTC & 26 Oktober 01:00 UTC
      if(!IsEUDST_UTC(D'2025.03.30 00:59:59') && IsEUDST_UTC(D'2025.03.30 01:00:00') &&
         IsEUDST_UTC(D'2025.10.26 00:59:59') && !IsEUDST_UTC(D'2025.10.26 01:00:00'))
         passed++;
      else
        {
         Print("[TimeNY SelfTest FAIL] Transisi EU DST 2025 tidak akurat");
         failed++;
        }

      // 4. Uji konversi manual Broker GMT+2 + DST_US (Musim Dingin & Musim Panas)
      CTimeNY testerSim;
      SRuntimeConfig simCfg;
      ZeroMemory(simCfg);
      simCfg.timeMode              = TIME_MANUAL_ONLY;
      simCfg.brokerWinterGMTOffset = 2;
      simCfg.brokerDSTRule         = DST_US;
      simCfg.sessionHourNY         = 9;
      simCfg.sessionMinuteNY       = 30;
      simCfg.maxSignalDelaySec     = 120;
      simCfg.tradeWeekends         = false;
      testerSim.Init(simCfg);

      // Musim dingin: 2025-01-15 16:30 Server (GMT+2) = 14:30 UTC = 09:30 EST
      MqlDateTime dtWinter, dtSummer;
      TimeToStruct(testerSim.ServerToNY(D'2025.01.15 16:30:00'), dtWinter);
      // Musim panas: 2025-07-15 16:30 Server (GMT+3) = 13:30 UTC = 09:30 EDT
      TimeToStruct(testerSim.ServerToNY(D'2025.07.15 16:30:00'), dtSummer);

      if(dtWinter.hour == 9 && dtWinter.min == 30 && dtSummer.hour == 9 && dtSummer.min == 30)
         passed++;
      else
        {
         PrintFormat("[TimeNY SelfTest FAIL] Simulasi GMT+2/DST_US gagal (Winter=%02d:%02d, Summer=%02d:%02d)",
                     dtWinter.hour, dtWinter.min, dtSummer.hour, dtSummer.min);
         failed++;
        }

      // 5. Uji gap 2 minggu Maret saat Broker pakai DST_EU tapi NY sudah masuk DST_US
      simCfg.brokerDSTRule = DST_EU;
      testerSim.Init(simCfg);
      // 2025-03-17: EU belum DST (GMT+2), NY sudah EDT (UTC-4) -> 09:30 ET = 13:30 UTC = 15:30 Server
      MqlDateTime dtGap;
      TimeToStruct(testerSim.ServerToNY(D'2025.03.17 15:30:00'), dtGap);
      if(dtGap.hour == 9 && dtGap.min == 30)
         passed++;
      else
        {
         PrintFormat("[TimeNY SelfTest FAIL] Simulasi gap EU vs US DST gagal (%02d:%02d)", dtGap.hour, dtGap.min);
         failed++;
        }

      PrintFormat("[TimeNY SelfTest] Selesai: %d PASS, %d FAIL", passed, failed);
      return (failed == 0);
     }
  };

#endif // __NYOPEN_EMA_CE_TIME_NY_MQH__
//+------------------------------------------------------------------+
