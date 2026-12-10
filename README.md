# CekMotor

Aplikasi iPhone untuk merawat motor: catat servis, pantau umur komponen lewat model 3D NMAX lama, dan rekam perjalanan (manual atau otomatis) yang langsung menambah odometer.

## Fitur

- **Kendaraan**: odometer besar, model 3D NMAX 2015–2019 yang bisa diputar, mode **X-ray** (bodi tembus pandang, komponen yang perlu dicek menyala), kartu "Periksa Segera".
- **Komponen**: 16 komponen bawaan NMAX (oli mesin, oli gardan, filter udara, CVT, V-belt, roller, kampas ganda, rem, minyak rem, air radiator, aki, ban, busi, throttle body) dengan interval jarak & waktu yang bisa diubah. Bisa menambah komponen sendiri.
- **Catat servis**: satu catatan bisa berisi banyak komponen (Ganti / Bersihkan / Periksa), biaya, bengkel. Jadwal dihitung ulang otomatis.
- **Perjalanan**: rekam manual, **Lacak Otomatis** (hemat baterai), peta rute berwarna sesuai kecepatan, grafik kecepatan, Live Activity di layar kunci & Dynamic Island.
- **Widget** layar utama dan layar kunci.
- **Cadangan**: file JSON (Files/WhatsApp/Drive) dan cadangan online dengan kode (kalau Supabase diaktifkan).

## Memasang di iPhone

File `.ipa` terbaru di-build otomatis oleh GitHub Actions setiap ada perubahan:

**https://github.com/ellan8888/CekMotor/releases/latest**

1. Unduh `CekMotor.ipa`.
2. Pasang lewat **iloader** di laptop (Import IPA), sama seperti Jejak Pulang. Bisa juga lewat SideStore (+ di My Apps).
3. Buka CekMotor, isi nama motor dan odometer.

Catatan Apple ID gratis:
- Aplikasi harus di-refresh tiap 7 hari. Data tidak hilang selama aplikasi tidak dihapus.
- CekMotor memakai **2 App ID** (aplikasi + widget). Batas Apple ID gratis 10 App ID per 7 hari.
- Kalau widget menampilkan contoh data saja, berarti App Group tidak terpasang oleh alat sideload. Status ini terlihat di Pengaturan → Data → Widget.

## Struktur proyek

| Folder | Isi |
|---|---|
| `MotorCore/` | Logika inti (Swift Package, dites otomatis): model data, katalog komponen NMAX, estimasi jadwal servis, pengolahan GPS & deteksi perjalanan otomatis, penyimpanan, cadangan, format angka Indonesia. |
| `CekMotor/` | Aplikasi SwiftUI: tampilan, perekam lokasi, Live Activity, viewer 3D SceneKit. |
| `CekMotor/Resources/Models/` | Model 3D hasil generator (`nmax_old.json` + `.bin`) dan material PBR (`materials.json`). |
| `CekMotorWidgets/` | Widget + Live Activity. |
| `Shared/` | Kode yang dipakai aplikasi dan widget. |
| `tools/model/` | Generator model 3D (Node + three.js) dan preview. |

### Model 3D

Model yang dipakai aplikasi (`Resources/Models/nmax_old.*`) dibuat dari bodi NMAX hasil unduhan (`tools/model/ext/nmax_old_source.glb`) ditambah komponen dalam buatan CekMotor (mesin, busi, throttle body, filter udara, radiator, aki) yang hanya tampil di mode X-ray.

```bash
cd tools/model
npm install
node import.mjs ext/nmax_old_source.glb nmax_old   # bodi impor + komponen dalam
CM_MODEL_NAME=nmax_old node build.mjs              # (cadangan) model 100% prosedural
python3 shoot.py /tmp/cek.png view=threequarter view=left xray=cvt
```

Peta bagian glb → material & tag ada di `import.mjs` (`MAP`). Tag dihubungkan ke komponen di `MotorCore/ComponentCatalog.swift`.

### Cadangan online

Memakai project Supabase `my-task-manager`, tapi terpisah total: tabel ada di skema privat `cekmotor` yang tidak bisa dibaca lewat API. Aplikasi hanya bisa memanggil 3 fungsi (`cekmotor_backup_put/get/info`) dengan hash SHA-256 dari kode cadangan. Server menyimpan 3 versi terakhir per kode. URL dan kunci publik ada di `project.yml` (`CMSupabaseURL`, `CMSupabaseKey`).

Build lokal di Mac: `brew install xcodegen && xcodegen generate && open CekMotor.xcodeproj`.
