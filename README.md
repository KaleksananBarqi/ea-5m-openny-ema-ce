# NYOpen_EMA_CE — MetaTrader 5 Expert Advisor

Expert Advisor (EA) **MQL5** modular berbasis strategi **New York Open Momentum (`09:30 ET` M5)** dengan filter **EMA 12** dan **Wide Trailing Stop Chandelier Exit (`22`, `8.0 x ATR`)**. Dirancang 100% *self-contained* tanpa ketergantungan file indikator eksternal, kompatibel untuk **Crypto CFD**, **Forex**, **Gold (`XAUUSD`)**, dan **US Indices** pada akun **Hedging** maupun **Netting**.

---

## Daftar Isi
- [Fitur Utama](#fitur-utama)
- [Logika Strategi & Proteksi Edge Case](#logika-strategi--proteksi-edge-case)
- [Struktur File Modular](#struktur-file-modular)
- [Instalasi & Kompilasi](#instalasi--kompilasi)
- [Daftar Input Parameters](#daftar-input-parameters)
- [Panduan Backtest & Optimasi Strategy Tester](#panduan-backtest--optimasi-strategy-tester)
- [Panduan Live / VPS Deployment & Notifikasi](#panduan-live--vps-deployment--notifikasi)
- [Lisensi & Disclaimer](#lisensi--disclaimer)

---

## Fitur Utama

- **Timeframe Terkunci & Bebas Look-Ahead Bias:** Dieksekusi di `PERIOD_M5` (bisa dipasang di chart timeframe mana saja). Sinyal dievaluasi tepat saat candle `09:30–09:35 ET` selesai (`shift = 1`).
- **DST-Aware Time Engine (`Live` & `Strategy Tester`):**
  - Saat **Live/Demo**, otomatis mendeteksi GMT offset broker dari `TimeCurrent() - TimeGMT()`, dibulatkan ke kelipatan 30 menit, dan hanya diperbarui di hari kerja untuk menghindari *weekend freeze*.
  - Saat **Strategy Tester**, otomatis memakai `InpBrokerWinterGMTOffset` + aturan DST (`DST_US`, `DST_EU`, atau `DST_NONE`) untuk konversi deterministik ke `America/New_York (ET)` lintas tahun.
- **Indikator Native 100% Self-Contained:** Menggunakan handle bawaan `iMA()` dan `iATR()` serta kalkulasi Chandelier Exit langsung di dalam EA (tanpa file `.ex5` indikator tambahan).
- **Position Sizing Dinamis & Validasi Margin:** Menghitung lot secara presisi dari `SYMBOL_TRADE_TICK_VALUE_LOSS` (fallback `SYMBOL_TRADE_TICK_VALUE`), `SYMBOL_TRADE_TICK_SIZE`, `SYMBOL_VOLUME_STEP` (pembulatan ke bawah/floor), serta validasi kecukupan margin via `OrderCalcMargin()`.
- **3 Mode Exit & 3 Mode Overlap Multi-Hari:** Mendukung *Pure Chandelier Trailing*, *Fixed Risk:Reward*, dan *Hybrid Partial Close*, serta aturan posisi lintas hari untuk akun Hedging maupun Netting.
- **Crash Recovery (Persistensi State):** Menyimpan state posisi (`initialSL`, `initialRiskMoney`, `ratchetSL`, `partialDone`, `layerIndex`, `isPaused`) di `MQL5\Files\` saat Live/Demo, dilengkapi fallback dari `HistorySelectByPosition()`, dan otomatis nonaktif (murni in-memory) saat Strategy Tester.
- **On-Chart Dashboard & Visualisasi:** Panel kontrol ringan dengan jam Server vs NY real-time, Floating Net PnL (termasuk Swap & Commission) dalam mata uang & **R-Multiple**, tombol **Pause/Resume EA**, tombol **Emergency Close All** (konfirmasi 2-klik 5 detik + auto-pause), serta visualisasi EMA & Chandelier Exit di chart.
- **Notifikasi Real-Time:** Dukungan **MT5 Mobile Push** (`SendNotification`) dan **Telegram Bot Webhook** (`WebRequest`) untuk Entry, Skip sinyal, Partial Close TP1, Trailing SL signifikan, Exit, dan Error eksekusi.

---

## Logika Strategi & Proteksi Edge Case

### 1. Sinyal Entry (`09:30–09:35 ET`)
1. Pada setiap pembentukan bar baru `InpExecTimeframe` (default `PERIOD_M5`), EA mengonversi waktu pembukaan bar yang baru saja close (`shift = 1`) ke waktu `America/New_York (ET)`.
2. Sinyal hanya diproses jika:
   - Jam buka bar tepat `09:30 ET` (atau sesuai `InpSessionHourNY:InpSessionMinuteNY`),
   - Hari sesuai aturan `InpTradeWeekends` (`false` = Senin–Jumat saja; ubah ke `true` untuk Crypto 24/7), dan
   - Keterlambatan terhadap waktu close bar (`09:35 ET`) tidak melebihi `InpMaxSignalDelaySec` (default `120` detik) sehingga gap panjang/hari libur/restart terlambat tidak memicu entry basi.
3. **Aturan Arah:**
   - **BUY:** `Close[1] > EMA[1]`
   - **SELL:** `Close[1] < EMA[1]`
4. **Filter Spread & Initial SL:**
   - Ditolak jika spread saat ini `> InpMaxSpreadPoints` (`0` = nonaktif).
   - Initial SL diambil dari level Chandelier Exit aktif saat bar `09:30 ET` close (`BUY` = CE Long Stop, `SELL` = CE Short Stop). Jika level CE berada di sisi yang salah dari harga pasar, jaraknya `<= SYMBOL_TRADE_STOPS_LEVEL`, atau di luar batas `InpMinSLPoints`–`InpMaxSLPoints`, **sinyal di-skip** dan dicatat di log/notifikasi.

### 2. Chandelier Exit (*Per-Position Ratchet*)
Kalkulasi mengikuti standar *High/Low* Chuck LeBeau:
- **Long Stop:** `HighestHigh(N) - ATR(N) * Multiplier`
- **Short Stop:** `LowestLow(N) + ATR(N) * Multiplier`

Setiap posisi menerapkan **Per-Position Ratchet**: SL hanya boleh bergeser searah tren (naik untuk BUY, turun untuk SELL) dan tidak pernah dimundurkan.
- `TRAIL_ON_NEW_BAR` (default): evaluasi `High`/`Low` dan `ATR` murni pada `shift = 1`.
- `TRAIL_ON_TICK`: menyertakan `High[0]`/`Low[0]` bar berjalan dengan `ATR[1]` agar responsif terhadap pergerakan ekstrem tanpa *repaint* ATR.

### 3. Mode Exit (`InpExitMode`)
- **`EXIT_TRAILING_CE` (Default):** Tanpa TP tetap; posisi di-trailing mengikuti pergerakan Chandelier Exit hingga tersentuh SL.
- **`EXIT_FIXED_RR`:** Initial SL di Chandelier Exit aktif, TP otomatis pada rasio `InpFixedRR` (default `2.0`).
- **`EXIT_HYBRID`:** Ketika harga menyentuh `TP1` (`InpHybridTP1_RR`, default `1.5R`), EA melakukan *partial close* sebesar `InpHybridClosePct` (default `50%`) dan membiarkan sisa lot di-trailing dengan Chandelier Exit (dengan opsi `InpHybridMoveBE` untuk menggeser SL minimal ke Breakeven setelah TP1). Jika lot terlalu kecil untuk dipecah di atas `SYMBOL_VOLUME_MIN`, *partial close* dilewati dan 100% posisi lanjut di-trailing.

### 4. Aturan Overlap Multi-Hari (`InpOverlapMode`)
- **`OVERLAP_IGNORE` (Default):** Abaikan sinyal baru jika masih ada posisi terbuka.
- **`OVERLAP_CLOSE_REVERSE`:** Abaikan jika sinyal searah; jika berlawanan arah, **tutup penuh** posisi lama terlebih dahulu baru buka posisi baru (konsisten di Hedging & Netting).
- **`OVERLAP_PYRAMID`:** Hanya izinkan tambah posisi **searah** hingga `InpMaxOpenPositions` (sinyal berlawanan arah di-skip). Pada akun **Netting**, SL posisi agregat otomatis disinkronkan ke level CE paling protektif.

### 5. Penanganan Rollover & `FreezeLevel`
- EA tidak melakukan *force close* menjelang rollover harian atau akhir pekan; **Swap + Commission** otomatis ikut dihitung ke Floating Net PnL dan R-Multiple di Dashboard.
- Jika `PositionModify()` tertahan oleh `SYMBOL_TRADE_FREEZE_LEVEL`, `SYMBOL_TRADE_STOPS_LEVEL`, atau pasar tutup saat rollover, EA menandai `trailRetryPending` dan melakukan **silent retry** di bar/tick berikutnya tanpa membanjiri log/notifikasi.

---

## Struktur File Modular

```text
MQL5/
└── Experts/
    └── NYOpen_EMA_CE/
        ├── NYOpen_EMA_CE.mq5           # Entry point EA (OnInit, OnDeinit, OnTick, OnTimer, OnChartEvent, OnTester)
        └── Include/
            ├── Types.mqh               # Enum input, struct SRuntimeConfig, SPositionState, SSignalInfo
            ├── TimeNY.mqh              # Konversi Server <-> UTC <-> NY (ET), US/EU DST Engine & SelfTest
            ├── Indicators.mqh          # Handle iMA() & iATR(), kalkulasi native Chandelier Exit & sinyal shift=1
            ├── RiskManager.mqh         # Dynamic lot sizing, OrderCalcMargin(), Spread/StopsLevel/FreezeLevel check
            ├── TradeExecutor.mqh       # Wrapper CTrade, auto-detect Filling Mode & Netting/Hedging, Exit & Overlap
            ├── StatePersistence.mqh    # Simpan/pulih state posisi di MQL5\Files\ (no-op di Strategy Tester)
            ├── Notifier.mqh            # MT5 Push Notification & Telegram Bot Webhook (WebRequest UTF-8)
            └── DashboardGUI.mqh        # Panel on-chart, tombol interaktif Pause/Close All, visual EMA & CE
```

---

## Instalasi & Kompilasi

1. Buka MetaTrader 5, klik `File -> Open Data Folder`.
2. Salin folder [`MQL5/Experts/NYOpen_EMA_CE`](MQL5/Experts/NYOpen_EMA_CE) dari repositori ini ke `<MT5 Data Folder>/MQL5/Experts/NYOpen_EMA_CE`.
3. Buka **MetaEditor** (tekan `F4` di MT5), buka `Experts/NYOpen_EMA_CE/NYOpen_EMA_CE.mq5`.
4. Tekan **F7 (Compile)** dan pastikan hasil di tab *Errors* adalah `0 errors, 0 warnings`.
5. Pastikan tombol **Algo Trading** di toolbar MT5 aktif saat memasang EA ke chart.

---

## Daftar Input Parameters

### 1. General & Execution
| Parameter | Default | Keterangan |
| --- | --- | --- |
| `InpMagicNumber` | `20260930` | Magic Number unik EA |
| `InpTradeComment` | `"NYOpen_EMA_CE"` | Komentar order |
| `InpExecTimeframe` | `PERIOD_M5` | Timeframe eksekusi (terkunci M5 default) |
| `InpMaxSpreadPoints` | `50` | Batas spread maksimum dalam points (`0` = nonaktif) |
| `InpSlippagePoints` | `20` | Toleransi slippage/deviation dalam points |
| `InpTradeWeekends` | `false` | Izinkan entry Sabtu/Minggu (`true` untuk Crypto 24/7) |

### 2. Time & DST Settings
| Parameter | Default | Keterangan |
| --- | --- | --- |
| `InpTimeMode` | `TIME_AUTO_LIVE_MANUAL_TESTER` | Auto-detect saat Live, Manual+DST saat Tester (`TIME_MANUAL_ONLY` untuk paksa manual di keduanya) |
| `InpBrokerWinterGMTOffset` | `2` | GMT Offset server broker saat Winter (`+2` untuk mayoritas broker NY-Close) |
| `InpBrokerDSTRule` | `DST_US` | Aturan DST server broker (`DST_US`, `DST_EU`, `DST_NONE`) |
| `InpSessionHourNY` | `9` | Jam target pembukaan sesi NY (`ET`) |
| `InpSessionMinuteNY` | `30` | Menit target pembukaan sesi NY (`ET`) |
| `InpMaxSignalDelaySec` | `120` | Batas keterlambatan setelah bar target close (detik) |

### 3. Strategy & Indicators
| Parameter | Default | Keterangan |
| --- | --- | --- |
| `InpEMAPeriod` | `12` | Periode EMA |
| `InpEMAAppliedPrice` | `PRICE_CLOSE` | Harga acuan EMA |
| `InpCEPeriod` | `22` | Periode lookback Highest High / Lowest Low & ATR Chandelier Exit |
| `InpCEMultiplier` | `8.0` | Multiplier ATR Chandelier Exit |
| `InpTrailingFrequency` | `TRAIL_ON_NEW_BAR` | `TRAIL_ON_NEW_BAR` (`shift=1`) atau `TRAIL_ON_TICK` (`High[0]/Low[0]` + `ATR[1]`) |

### 4. Exit & Overlap Management
| Parameter | Default | Keterangan |
| --- | --- | --- |
| `InpExitMode` | `EXIT_TRAILING_CE` | `EXIT_TRAILING_CE`, `EXIT_FIXED_RR`, atau `EXIT_HYBRID` |
| `InpFixedRR` | `2.0` | Rasio Risk:Reward untuk `EXIT_FIXED_RR` |
| `InpHybridTP1_RR` | `1.5` | Rasio TP1 untuk `EXIT_HYBRID` |
| `InpHybridClosePct` | `50.0` | Persentase lot yang ditutup di TP1 (`EXIT_HYBRID`) |
| `InpHybridMoveBE` | `false` | Geser SL ke Breakeven setelah TP1 jika CE masih di bawah/atas Entry |
| `InpOverlapMode` | `OVERLAP_IGNORE` | `OVERLAP_IGNORE`, `OVERLAP_CLOSE_REVERSE`, atau `OVERLAP_PYRAMID` |
| `InpMaxOpenPositions` | `3` | Maksimal layer searah saat `OVERLAP_PYRAMID` |

### 5. Risk & Position Sizing
| Parameter | Default | Keterangan |
| --- | --- | --- |
| `InpRiskBase` | `RISK_BALANCE` | Basis kalkulasi risiko: `RISK_BALANCE` atau `RISK_EQUITY` |
| `InpRiskPercent` | `1.0` | Persentase risiko per trade (`0.01` – `100.0`) |
| `InpMinSLPoints` | `0.0` | Jarak SL minimum dalam points (`0` = ikuti `StopsLevel` broker) |
| `InpMaxSLPoints` | `0.0` | Jarak SL maksimum dalam points (`0` = tanpa batas) |

### 6. Visuals, Dashboard & Notifications
| Parameter | Default | Keterangan |
| --- | --- | --- |
| `InpShowDashboard` | `true` | Tampilkan panel kontrol on-chart |
| `InpDrawIndicators` | `true` | Gambar EMA & garis Chandelier Exit di chart |
| `InpVisualLookbackBars` | `200` | Jumlah bar historis untuk visualisasi Chandelier Exit |
| `InpPushNotifications` | `false` | Kirim notifikasi ke aplikasi MT5 Mobile |
| `InpEnableTelegram` | `false` | Kirim notifikasi ke Telegram Bot Webhook |
| `InpTelegramBotToken` | `""` | Token Bot Telegram |
| `InpTelegramChatID` | `""` | Chat ID Telegram |
| `InpTelegramTrailMinR` | `0.25` | Threshold minimal pergeseran SL (satuan R) sebelum mengirim notif trailing |

### 7. Strategy Tester Optimization
| Parameter | Default | Keterangan |
| --- | --- | --- |
| `InpTesterMetric` | `METRIC_PF_X_RF` | Metrik skor `OnTester()`: `METRIC_PF_X_RF`, `METRIC_EXPECTANCY_R`, atau `METRIC_RECOVERY_FACTOR` |
| `InpMinTesterTrades` | `30` | Jumlah trade minimum agar skor `OnTester()` valid (di bawahnya mengembalikan `0.0`) |

---

## Panduan Backtest & Optimasi Strategy Tester

1. **Verifikasi Jam Server Broker:** Sebelum backtest, pastikan `InpBrokerWinterGMTOffset` dan `InpBrokerDSTRule` sesuai dengan data historis broker kamu (mayoritas broker ECN/NY-Close memakai Winter `GMT+2` dan `DST_US`; sebagian broker Eropa memakai `DST_EU`; broker Crypto non-DST biasanya `GMT+0` dan `DST_NONE`).
2. **Cek Self-Test DST:** Saat menjalankan single backtest (non-optimasi), lihat tab **Journal** dan pastikan muncul:
   ```text
   [TimeNY SelfTest] Selesai: 5 PASS, 0 FAIL
   ```
3. **Mode Modeling:** Gunakan **1 Minute OHLC** untuk iterasi cepat atau **Every tick based on real ticks** untuk validasi final (terutama untuk `EXIT_FIXED_RR`, `EXIT_HYBRID`, atau `TRAIL_ON_TICK`).
4. **Kecepatan Optimasi:** Panel Dashboard, gambar indikator, disk I/O persistensi, dan `WebRequest`/log verbose otomatis dimatikan saat *non-visual backtest* dan *Genetic Optimization*.
5. **Custom Optimization Metric:** Pada dropdown *Optimization criterion* di Strategy Tester, pilih **Custom max** untuk menggunakan skor dari `OnTester()` (dengan proteksi minimum `InpMinTesterTrades` dan pembatasan `Profit Factor <= 10.0`).

---

## Panduan Live / VPS Deployment & Notifikasi

### Setup Telegram Bot Webhook
1. Di MT5, buka `Tools -> Options -> Expert Advisors`.
2. Centang **Allow WebRequest for listed URL**.
3. Tambahkan URL berikut:
   ```text
   https://api.telegram.org
   ```
4. Masukkan `InpTelegramBotToken` dan `InpTelegramChatID` pada input EA, lalu set `InpEnableTelegram = true`.

### Setup Push Notification MT5 Mobile
1. Buka `Tools -> Options -> Notifications`.
2. Centang **Enable Push Notifications**, masukkan **MetaQuotes ID** dari aplikasi MT5 Mobile kamu, lalu set `InpPushNotifications = true`.

### Kontrol Dashboard & Crash Recovery
- **`PAUSE EA` / `RESUME EA`:** Menghentikan sementara pembukaan entry baru. Posisi yang sudah terbuka **tetap dikelola** (Trailing SL CE dan Partial Close TP1 tetap berjalan normal).
- **`CLOSE ALL` (Konfirmasi 2-Klik):** Klik pertama mengubah tombol menjadi `CONFIRM? (5s)`. Klik kedua dalam 5 detik akan menutup seluruh posisi milik simbol & `InpMagicNumber` ini, mengirim notifikasi, lalu otomatis mengubah status EA ke **PAUSED**.
- **File Persistensi:** Disimpan di `<MT5 Data Folder>/MQL5/Files/NYOpen_EMA_CE_<Symbol>_<Magic>.dat`. Jika terminal/VPS restart, EA otomatis memulihkan state saat `OnInit()`.

---

## Lisensi & Disclaimer

- Proyek ini dilisensikan di bawah **MIT License** — lihat berkas [LICENSE](LICENSE).
- **Disclaimer:** Perdagangan Forex, Komoditas, Indeks, dan Crypto CFD memiliki risiko kerugian finansial yang tinggi. Lakukan pengujian menyeluruh di Strategy Tester dan akun Demo sebelum menjalankan EA pada akun Live.
