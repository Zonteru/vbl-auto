# VBL Auto — Volleyball Legends

Script Luau satu file untuk **auto redeem code** dan **auto spin** (Styles + Abilities) di Volleyball Legends. Tanpa key, tanpa dependency luar, jalan di Delta / Xeno / Wave / Solara dan executor mobile/PC sejenis.

## Cara pakai

Paste satu baris ini di executor:

```lua
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/Zonteru/vbl-auto@main/vbl_auto.lua"))()
```

Syarat & urutan singkat:

1. Masuk ke Volleyball Legends dan tunggu sampai **di lobby** (bukan loading screen).
2. Execute script di atas. Window **VBL Auto** langsung muncul.
3. **Auto redeem** jalan otomatis setelah ±1 detik: buka `Shop > Codes`, isi code, tekan `USE CODE!`. Butuh **Level 15+**.
4. **Auto spin** dinyalakan lewat toggle `Auto spin styles` / `Auto spin abilities`.
5. `Use lucky spins` = ON → `Roll(true)` (lucky spin). OFF → `Roll(false)` (spin biasa).
6. Target style/ability diisi bebas, pisahkan dengan koma, contoh `Oikawa, Hinata`. Kalau cocok, auto spin berhenti sendiri dan muncul notifikasi. Kosongkan = spin terus sampai toggle dimatikan.

## Fitur window

| Kontrol | Fungsi |
|---|---|
| `Auto redeem on load` | Jalankan redeem otomatis saat script di-load. |
| `Redeem all now` | Paksa redeem semua code (abaikan cache). |
| `Reset` | Hapus cache "sudah dicoba" untuk akun ini, jadi semua code dicoba lagi. |
| `Auto spin styles` / `Auto spin abilities` | Toggle auto spin per jenis. |
| `Use lucky spins` | Pilih lucky (`true`) atau normal (`false`) saat memanggil remote Roll. |
| `Roll delay (seconds)` | Jeda antar spin (0.15 – 60 detik, default 0.7). |
| `Style target(s)` / `Ability target(s)` | Target stop, dipisah koma. Mendukung partial match (case-insensitive). |

Tombol `-` di kanan atas untuk minimize, `x` untuk unload script. Window bisa di-drag lewat title bar.

## Cara kerja singkat

- **Auto redeem** mencari UI game langsung di `PlayerGui`: tombol `Shop` → tab `Codes` → TextBox placeholder `Type code here` → tombol `USE CODE!`. Kalau UI belum muncul (misalnya masih loading), dicoba ulang beberapa kali. Code yang sudah disubmit dicatat di `vbl_auto_cache.json` per UserId; cache ini yang dibaca saat redeem otomatis berikutnya supaya tidak klik berulang.
- **Auto spin** mencari remote Knit `StyleService` / `StylesService` / `AbilityService` (dan nama serupa) yang punya remote `Roll`/`Spin`/`Reroll`, lalu memanggil `InvokeServer(lucky)`. Kalau remote tidak ada atau error, script jatuh ke mode fallback: membuka panel Styles/Abilities lalu mengklik tombol Spin di UI game.
- Auto spin berhenti otomatis kalau: target tercapai, toggle dimatikan, remote mengembalikan `false` ±6 kali berturut-turut (kemungkinan spin habis), atau error ±8 kali berturut-turut.
- Cek hasil di display style (`Interface.Lobby.Styles.TopPanel.DisplayName` / `JerseyBack.StyleName`) dan ability (`Interface.Lobby.Abilities`, label `Subheader = EQUIPPED`).

## Edit daftar code

Buka bagian atas `vbl_auto.lua`:

```lua
local CONFIG = {
    codes = {
        "UPDATE_100",
        "TSH_IS_BACK",
        "CLANS",
        "UPDATE_99",
        "SEASON_21",
        "LET_IT_SNOW",
    },
    ...
}
```

Kalau ada code baru, tinggal tambahkan di list itu lalu push ulang ke GitHub.

## Update script dan cache URL

URL-nya sengaja dipatok ke jsDelivr biar **nggak pernah berubah**:

```text
https://cdn.jsdelivr.net/gh/Zonteru/vbl-auto@main/vbl_auto.lua
```

jsDelivr nyimpen cache `@main` sampai ±12 jam. Kalau habis push update dan mau langsung fresh tanpa nunggu, buka link purge ini sekali di browser (atau `HttpGet` lewat executor):

```text
https://purge.jsdelivr.net/gh/Zonteru/vbl-auto@main/vbl_auto.lua
```

Tunggu ±5 detik, URL di atas langsung balik versi terbaru. Nggak perlu ganti URL atau nambah `?v=` lagi.

## Test lokal (opsional)

Di Windows, folder `test/` berisi mock Roblox untuk menguji logika script tanpa game:

```powershell
powershell -ExecutionPolicy Bypass -File test\run.ps1
```

Output akhirnya `60 passed, 0 failed` kalau semua oke. Ini hanya menguji logika script (UI automation, cache, remote discovery, auto spin, unload), bukan koneksi ke server game asli.
