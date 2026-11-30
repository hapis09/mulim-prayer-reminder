# Muslim Prayer Reminder 🕌

Pengingat sholat 5 waktu untuk **Windows** yang berjalan diam-diam di background (ikon bulan sabit di system tray). Jadwal dihitung otomatis dari lokasi laptop, tanpa perlu internet.

## Fitur

| Kapan | Notifikasi |
|---|---|
| 15 menit sebelum waktu sholat | "15 menit lagi masuk waktu Ashar" |
| 5 menit sebelum waktu sholat | "5 menit lagi masuk waktu Ashar" |
| Masuk waktu sholat | Notifikasi + popup + suara: "Waktu Ashar telah tiba" |
| 1 jam setelah adzan | "Sudah sholat Ashar?" + pesan acak dari `pesan-setelah-adzan.txt` |

- **Jadwal offline**, metode **Kemenag RI**: Subuh 20°, Isya 18°, Ashar Syafi'i, ihtiyat 2 menit. Hasilnya cocok dengan Aladhan (metode Kemenag), selisih sekitar 2 menit karena ihtiyat.
- **Lokasi otomatis**: pertama dari Windows Location, lalu perkiraan dari IP ([ipwho.is](https://ipwho.is)), lalu lokasi terakhir yang tersimpan. Kalau semuanya gagal, dipakai Jakarta. Lokasi dideteksi ulang setiap hari.
- **Pengingat 1 jam setelah adzan** hanya dikirim bila laptop menyala dan **tidak terkunci**. Saat laptop sleep, hibernate, mati, atau layar lock, pengingat ini dilewati.
- **Kalau laptop sleep**, notifikasi yang sudah lewat lebih dari 3 menit tidak dimunculkan saat laptop bangun, supaya tidak menumpuk.
- Hari Jumat, "Dzuhur" ditampilkan sebagai "Jumat".
- **Autostart** lewat Task Scheduler. Setiap 30 menit dicek ulang; kalau aplikasi tertutup, otomatis dinyalakan lagi.

## Kebutuhan

- Windows 10/11
- Windows PowerShell 5.1 (sudah bawaan Windows, tidak perlu install apa pun)

## Instalasi

1. Unduh project ini: tombol **Code → Download ZIP** lalu ekstrak, atau:
   ```powershell
   git clone https://github.com/<username>/muslim-prayer-reminder.git
   ```
2. Buka PowerShell di folder project, lalu jalankan:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```
3. Ikon bulan sabit hijau muncul di system tray (pojok kanan bawah, mungkin di balik tanda **^**), disertai notifikasi "Muslim Prayer Reminder aktif".

Selesai. Mulai sekarang aplikasi otomatis berjalan setiap kali kamu login Windows.

> Kalau diunduh sebagai ZIP dan Windows memblokir script, jalankan dulu:
> ```powershell
> Get-ChildItem -Recurse | Unblock-File
> ```

> **Jangan memindahkan folder** setelah instalasi, karena Task Scheduler menyimpan path-nya. Kalau ingin pindah folder, jalankan `uninstall.ps1`, pindahkan foldernya, lalu jalankan `install.ps1` lagi.

## Cara pakai

### Menu di ikon tray
- **Arahkan kursor** ke ikon: sholat berikutnya dan sisa waktunya, mis. "Berikutnya: Ashar 15:07 (1j 20m lagi)".
- **Klik dua kali** ikon: jadwal lengkap hari ini beserta lokasi.
- **Klik kanan** ikon:

| Menu | Fungsi |
|---|---|
| (daftar jadwal) | Imsak sampai Isya hari ini; sholat berikutnya ditandai `<- berikutnya` |
| Lihat jadwal lengkap | Jendela jadwal + lokasi + sumber lokasi |
| Tes notifikasi | Mencoba memunculkan notifikasi |
| Perbarui lokasi | Deteksi ulang lokasi (mis. setelah pindah kota) |
| Buka pengaturan (config.json) | Membuka pengaturan di Notepad |
| Muat ulang pengaturan | Menerapkan perubahan `config.json` tanpa restart |
| Keluar | Menutup aplikasi (akan hidup lagi otomatis maksimal 30 menit kemudian, atau saat login berikutnya) |

### Melihat jadwal di terminal
```powershell
powershell -ExecutionPolicy Bypass -File .\PrayerReminder.ps1 -PrintTimes
```
Untuk lokasi dan tanggal tertentu:
```powershell
powershell -ExecutionPolicy Bypass -File .\PrayerReminder.ps1 -PrintTimes -Lat -6.2088 -Lon 106.8456 -Date 2026-12-01
```

### Menjalankan manual (tanpa autostart)
```powershell
powershell -ExecutionPolicy Bypass -WindowStyle Hidden -File .\PrayerReminder.ps1
```

## Menambah pesan setelah adzan

Buka `pesan-setelah-adzan.txt`, lalu tambahkan **satu pesan per baris**:

```text
# Baris yang diawali # diabaikan
1 jam sudah berlalu semenjak adzan berkumandang, Sholatlah segera sebelum di sholatkan
1 jam sudah berlalu semenjak adzan berkumandang, Sholatlah, rezeki bukan datang karena kamu bekerja, melainkan karena Allah yang memberinya
Sudahkah kamu sholat {sholat}? Jangan ditunda lagi ya.
```

- Setiap pengingat memilih satu pesan **secara acak**, dan tidak memakai pesan yang sama dua kali berturut-turut.
- `{sholat}` otomatis diganti nama sholat, mis. `Ashar`.
- File dibaca ulang setiap kali notifikasi muncul, jadi pesan baru langsung terpakai **tanpa restart**.
- Simpan dengan encoding **UTF-8** (Notepad: *Save as* → Encoding: UTF-8).

## Pengaturan (`config.json`)

File ini dibuat otomatis saat aplikasi pertama kali berjalan. Setelah mengubahnya: klik kanan ikon → **Muat ulang pengaturan**.

| Kunci | Default | Arti |
|---|---|---|
| `autoDetectLocation` | `true` | `false` = selalu pakai `latitude`/`longitude` manual |
| `latitude`, `longitude`, `locationName` | `null` | Lokasi manual, juga dipakai sebagai cadangan |
| `fajrAngle`, `ishaAngle` | `20`, `18` | Sudut Subuh/Isya (Kemenag 20/18, MWL 18/17) |
| `asrFactor` | `1` | 1 = Syafi'i, 2 = Hanafi |
| `ihtiyatMinutes` | `2` | Menit kehati-hatian yang ditambahkan ke tiap waktu |
| `reminderMinutes` | `[15, 5]` | Menit pengingat **sebelum** waktu sholat |
| `afterAdhanMinutes` | `[60]` | Menit pengingat **setelah** adzan (`[]` = matikan, `[30, 60]` = dua kali) |
| `notifyPrayers` | 5 waktu | Sholat yang diingatkan, mis. `["Subuh", "Maghrib", "Isya"]` |
| `showPopupAtPrayerTime` | `true` | Tampilkan jendela popup saat masuk waktu |
| `playSound` | `true` | Bunyikan suara saat masuk waktu |
| `adhanSoundFile` | `""` | Path file `.wav` adzan, mis. `C:\\Musik\\adzan.wav` |

Contoh lokasi manual (Bandung):
```json
"autoDetectLocation": false,
"latitude": -6.9175,
"longitude": 107.6191,
"locationName": "Bandung"
```

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```
Perintah ini menghapus autostart dan menghentikan aplikasi. Setelah itu folder project boleh dihapus.

## Troubleshooting

| Masalah | Solusi |
|---|---|
| Notifikasi tidak muncul | Matikan **Focus / Do Not Disturb**. Pastikan notifikasi untuk *Windows PowerShell* aktif di Settings → System → Notifications. |
| Lokasi salah atau terdeteksi dari IP | Settings → Privacy & security → Location → aktifkan *Location services* dan *Let desktop apps access your location*, lalu klik **Perbarui lokasi**. Atau isi lokasi manual di `config.json`. |
| Pengingat terlewat | Saat laptop sleep atau lid ditutup (Modern Standby), aplikasi ikut berhenti. Cek `reminder.log`: baris "Terlewat" atau "Dilewati" menjelaskan alasannya. |
| Muncul "sudah berjalan" | Aplikasi sudah aktif. Cari ikonnya di system tray (klik **^**). |
| Ingin melihat apa yang terjadi | Buka `reminder.log` di folder project. |

## Struktur file

| File | Keterangan |
|---|---|
| `PrayerReminder.ps1` | Aplikasi utama (perhitungan jadwal, tray, notifikasi) |
| `install.ps1` / `uninstall.ps1` | Pasang / hapus autostart (Task Scheduler) |
| `pesan-setelah-adzan.txt` | Daftar pesan pengingat setelah adzan |
| `config.json` | Pengaturan (dibuat otomatis, tidak ikut di-commit) |
| `location-cache.json`, `reminder.log` | Cache lokasi dan log (tidak ikut di-commit) |

## Kredit

Algoritma perhitungan waktu sholat diadaptasi dari [PrayTimes.org](http://praytimes.org) (Hamid Zarrabi-Zadeh).
