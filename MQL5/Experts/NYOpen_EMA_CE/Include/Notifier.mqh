//+------------------------------------------------------------------+
//|                                                     Notifier.mqh |
//|        Notifikasi MT5 Mobile Push & Telegram Bot Webhook         |
//+------------------------------------------------------------------+
#ifndef __NYOPEN_EMA_CE_NOTIFIER_MQH__
#define __NYOPEN_EMA_CE_NOTIFIER_MQH__

#include "Types.mqh"

//+------------------------------------------------------------------+
//| Kelas CNotifier: Mengirim Peringatan Entry, Trail, Exit & Error  |
//+------------------------------------------------------------------+
class CNotifier
  {
private:
   string            m_symbol;
   SRuntimeConfig    m_cfg;
   bool              m_isTester;
   bool              m_warnedWebRequest;

   //--- Encode string UTF-8 ke format x-www-form-urlencoded (%XX)
   string            UrlEncode(const string text) const
     {
      uchar utf8[];
      int len = StringToCharArray(text, utf8, 0, WHOLE_ARRAY, CP_UTF8);
      if(len <= 1)
         return "";

      string encoded = "";
      // len mencakup null terminator di akhir array, jadi iterasi sampai len - 1
      for(int i = 0; i < len - 1; i++)
        {
         uchar c = utf8[i];
         bool isSafe = ((c >= 'A' && c <= 'Z') ||
                        (c >= 'a' && c <= 'z') ||
                        (c >= '0' && c <= '9') ||
                        c == '-' || c == '_' || c == '.' || c == '~');
         if(isSafe)
            encoded += ShortToString((ushort)c);
         else if(c == ' ')
            encoded += "+";
         else
            encoded += StringFormat("%%%02X", c);
        }
      return encoded;
     }

   //--- Mengirim push notification bawaan MT5 Mobile (maks ~255 karakter)
   void              SendPush(const string msg) const
     {
      if(m_isTester || !m_cfg.pushNotifications)
         return;

      string clean = msg;
      StringReplace(clean, "\n", " | ");
      if(StringLen(clean) > 250)
         clean = StringSubstr(clean, 0, 247) + "...";

      SendNotification(clean);
     }

   //--- Mengirim pesan via Telegram Bot API (POST form-urlencoded)
   void              SendTelegram(const string msg)
     {
      if(m_isTester || !m_cfg.enableTelegram)
         return;

      if(m_cfg.telegramBotToken == "" || m_cfg.telegramChatID == "")
         return;

      string url = StringFormat("https://api.telegram.org/bot%s/sendMessage", m_cfg.telegramBotToken);
      string body = StringFormat("chat_id=%s&text=%s",
                                 UrlEncode(m_cfg.telegramChatID),
                                 UrlEncode(msg));

      uchar postData[];
      int dataLen = StringToCharArray(body, postData, 0, WHOLE_ARRAY, CP_UTF8);
      if(dataLen > 0)
         ArrayResize(postData, dataLen - 1); // Buang null terminator

      uchar  result[];
      string resultHeaders = "";
      string headers = "Content-Type: application/x-www-form-urlencoded\r\n";

      ResetLastError();
      int res = WebRequest("POST", url, headers, 5000, postData, result, resultHeaders);

      if(res == -1)
        {
         int err = GetLastError();
         if(err == 4014 && !m_warnedWebRequest)
           {
            m_warnedWebRequest = true;
            Print("[NOTIFIER WARNING] WebRequest diblokir (err=4014). Tambahkan 'https://api.telegram.org' di Tools -> Options -> Expert Advisors -> Allow WebRequest.");
           }
         else if(err != 4014)
           {
            PrintFormat("[NOTIFIER ERROR] Telegram WebRequest gagal, err=%d", err);
           }
        }
      else if(res < 200 || res >= 300)
        {
         PrintFormat("[NOTIFIER ERROR] Telegram HTTP status=%d", res);
        }
     }

   //--- Dispatch serentak ke kanal aktif
   void              Dispatch(const string msg)
     {
      if(m_isTester)
         return;

      SendPush(msg);
      SendTelegram(msg);
     }

public:
                     CNotifier(void)
     {
      m_symbol           = "";
      m_isTester         = false;
      m_warnedWebRequest = false;
      ZeroMemory(m_cfg);
     }

   void              Init(const string symbol, const SRuntimeConfig &cfg)
     {
      m_symbol           = symbol;
      m_cfg              = cfg;
      m_isTester         = (bool)MQLInfoInteger(MQL_TESTER);
      m_warnedWebRequest = false;
     }

   //--- Notifikasi Entry posisi baru
   void              NotifyEntry(const string execSummary)
     {
      string msg = StringFormat("[NYOpen_EMA_CE] %s\n%s", m_symbol, execSummary);
      Dispatch(msg);
     }

   //--- Notifikasi Skip sinyal (invalid CE / StopsLevel / Spread)
   void              NotifySkip(const string skipReason)
     {
      string msg = StringFormat("[NYOpen_EMA_CE] %s SKIP SINYAL\nAlasan: %s", m_symbol, skipReason);
      Dispatch(msg);
     }

   //--- Notifikasi Partial Close TP1 (EXIT_HYBRID)
   void              NotifyPartialClose(const ulong ticket, const double closeLot, const double tp1Price)
     {
      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      string msg = StringFormat("[NYOpen_EMA_CE] %s PARTIAL TP1\nTicket: #%I64u | Close: %.2f lot @ %.*f",
                                m_symbol, ticket, closeLot, digits, tp1Price);
      Dispatch(msg);
     }

   //--- Notifikasi Trailing SL signifikan (hanya jika >= telegramTrailMinR)
   void              NotifyTrailingSL(const ulong ticket,
                                      const double oldSL,
                                      const double newSL,
                                      const double shiftR)
     {
      if(shiftR < m_cfg.telegramTrailMinR)
         return;

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      string msg = StringFormat("[NYOpen_EMA_CE] %s TRAILING CE (+%.2fR)\nTicket: #%I64u | SL: %.*f -> %.*f",
                                m_symbol, shiftR, ticket, digits, oldSL, digits, newSL);
      Dispatch(msg);
     }

   //--- Notifikasi saat posisi tertutup (SL/TP/Manual/Reverse/Emergency)
   void              NotifyExit(const ulong ticket,
                                const string reason,
                                const double netProfit,
                                const double rMultiple)
     {
      string accCur = AccountInfoString(ACCOUNT_CURRENCY);
      string msg = StringFormat("[NYOpen_EMA_CE] %s EXIT (%s)\nTicket: #%I64u | Net: %+.2f %s (%+.2fR)",
                                m_symbol, reason, ticket, netProfit, accCur, rMultiple);
      Dispatch(msg);
     }

   //--- Notifikasi Error eksekusi
   void              NotifyError(const string errorText)
     {
      string msg = StringFormat("[NYOpen_EMA_CE] %s ERROR\n%s", m_symbol, errorText);
      Dispatch(msg);
     }
  };

#endif // __NYOPEN_EMA_CE_NOTIFIER_MQH__
//+------------------------------------------------------------------+
