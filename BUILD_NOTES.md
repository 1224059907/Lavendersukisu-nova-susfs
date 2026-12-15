# Catatan Build Kernel 4.4 (`lavender`): SukiSU-Nova + SuSFS + KPM

* **Target Perangkat:** Xiaomi Redmi Note 7 (`lavender` / `sdm660`)
* **Base Kernel:** `stormbreaker-project/kernel_xiaomi_lavender` (Linux `4.4.205`, branch `oldcam-hmp`, Non-GKI)
* **Environment Build:** Ubuntu (proot-distro di Termux ARM64) dengan Clang

---

## Bagian 1: Integrasi SukiSU-Nova & SuSFS v2.4.0

### 1.1. Setup SukiSU-Nova Cabang `builtin`
Untuk kernel non-GKI lama (4.4) tanpa *kprobes* penuh, digunakan cabang **`builtin`** yang sudah menyertakan dukungan SuSFS dan KPM di dalam pohon sumbernya:
```bash
cd ~/kernel_xiaomi_lavender
curl -LSs "https://shirkneko.top" | bash -s builtin
```

### 1.2. Menerapkan Patch Core SuSFS 4.4
Repo `SukiSU_patch` hanya memiliki *manual syscall hooks* (sampai 4.9) dan tidak memuat file core SuSFS. Patch core SuSFS khusus Linux 4.4 diambil dari `NonGKI_Kernel_Build_2nd`:
```bash
patch -p1 < ~/NonGKI_Kernel_Build_2nd/Patches/Patch/susfs_patch_to_4.4.patch
```

### 1.3. Error & Solusi Selama Tahap SuSFS
* **Mentok di *splash logo* (sebelumnya):**
  * **Penyebab:** Terjadi *double hook* antara *manual hook* dan `CONFIG_KSU_TAMPER_SYSCALL_TABLE=y` atau `SUS_SU=y`.
  * **Solusi:** Pastikan hanya memakai **satu** metode *hooking*. Jika memakai `SUSFS_INLINE_HOOK`, matikan `TAMPER_SYSCALL_TABLE`.
* **Konflik `./fs/proc/cmdline.c.rej`:**
  * **Penyebab:** Kernel Stormbreaker sudah memiliki modifikasi kustom (`patch_safetynet_flags`) sehingga baris konteks `cmdline_proc_show` berbeda.
  * **Solusi:** Sisipkan blok `#ifdef CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG` secara manual ke bagian atas `cmdline_proc_show()` di `fs/proc/cmdline.c`, lalu hapus `fs/proc/cmdline.c.rej`.
* **Kernel berhasil *boot*, tapi SukiSU berstatus `"Tidak terpasang"`:**
  * **Penyebab:** Ketika `CONFIG_KSU_SUSFS=y` aktif, SukiSU-Nova otomatis beralih ke mode `SUSFS_INLINE_HOOK` dan mengabaikan `TAMPER_SYSCALL_TABLE`, sementara *inline hook*-nya belum disuntikkan ke file `fs/` dan `kernel/`.
  * **Solusi:** Jalankan `bash ~/NonGKI_Kernel_Build_2nd/Patches/susfs_inline_hook_patches.sh`, lalu ubah config menjadi `CONFIG_KSU_TAMPER_SYSCALL_TABLE=n` dan `CONFIG_KSU_SUSFS_INLINE_HOOK=y`.
* **Error `undefined reference to ksu_hide_setprocattr` di `security/selinux/hooks.c`:**
  * **Penyebab:** Script *inline hook* versi 2.3.00 menyisipkan pemanggilan `ksu_hide_setprocattr()`, sedangkan simbol tersebut sudah tidak dipakai di SukiSU-Nova terbaru.
  * **Solusi:** Hapus deklarasi `extern int ksu_hide_setprocattr(...)` dan baris pemanggilannya di dalam fungsi `selinux_setprocattr()` pada `security/selinux/hooks.c`.
* **Error `git push` (`index-pack failed`) ke GitHub:**
  * **Penyebab:** Riwayat *commit* lama dari repo hasil *shallow clone* terlalu besar/terpotong untuk dikirim ke repo GitHub baru.
  * **Solusi:** Buat *orphan branch* baru (`git checkout --orphan clean-main`), buat satu *commit* bersih, ganti nama ke `oldcam-hmp`, lalu `git push`.

### 1.4. Konfigurasi Final SukiSU + SuSFS di `lavender-perf_defconfig`
```makefile
CONFIG_KSU=y
CONFIG_KSU_TAMPER_SYSCALL_TABLE=n
CONFIG_KSU_SUSFS=y
CONFIG_KSU_SUSFS_INLINE_HOOK=y
CONFIG_KSU_SUSFS_SUS_PATH=y
CONFIG_KSU_SUSFS_SUS_MOUNT=y
CONFIG_KSU_SUSFS_SUS_KSTAT=y
CONFIG_KSU_SUSFS_SPOOF_UNAME=y
CONFIG_KSU_SUSFS_ENABLE_LOG=y
CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
CONFIG_KSU_SUSFS_SUS_MAP=y
CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y
```

---

## Bagian 2: Integrasi KPM (Kernel Patch Module) di Linux 4.4

### 2.1. Persiapan Source & Config KPM
1. **Backport Header Memori (`drivers/kernelsu/include/prelude.h`):** Linux 4.4 belum memiliki `<linux/set_memory.h>` (baru ada di 4.19; fungsinya ada di `<asm/cacheflush.h>`):
   ```c
   #if LINUX_VERSION_CODE >= KERNEL_VERSION(4, 19, 0)
   #include <linux/set_memory.h>
   #else
   #include <asm/cacheflush.h>
   #endif
   ```
2. **Aktifkan Config KPM & Kallsyms di `lavender-perf_defconfig`:**
   ```makefile
   CONFIG_KPM=y
   CONFIG_DEBUG_KERNEL=y
   CONFIG_KALLSYMS=y
   CONFIG_KALLSYMS_ALL=y
   ```

### 2.2. Error & Solusi Selama Tahap KPM
* **`patch` berhenti bertanya `Skip this patch? [y]` & banyak `.rej` x86/lustre:**
  * **Penyebab:** Patch `set_memory_to_49_and_low.patch` menyentuh banyak file dokumentasi `.rst` dan arsitektur `x86` yang tidak ada di ARM64 4.4.
  * **Solusi:** Jangan pakai patch raksasa tersebut; cukup gunakan *wrapper* `#if LINUX_VERSION_CODE` di `prelude.h` dan bersihkan `.rej`.
* **Warning `KPM selects KALLSYMS_ALL which has unmet direct dependencies (DEBUG_KERNEL)`:**
  * **Penyebab:** Di Linux 4.4, `CONFIG_KALLSYMS_ALL=y` tidak bisa aktif jika `CONFIG_DEBUG_KERNEL` mati.
  * **Solusi:** Tambahkan `CONFIG_DEBUG_KERNEL=y` ke `lavender-perf_defconfig`.
* **Mem-patch `Image` dengan `patch_android` membuat akses root hilang:**
  * **Penyebab:** `patch_android` menimpa *syscall hook* dengan injeksi KernelPatch penuh sehingga merusak *inline hook* SukiSU-Nova.
  * **Solusi:** Gunakan `kptools-android` (`./kptools-android -p -i Image -k kpimg -o oImage`) agar hanya menyuntikkan *bridge* `kpimg` tanpa merusak root.
* **Akses root & SuSFS normal, tetapi KPM di Manager masih `Unsupported`:**
  * **Penyebab:** `drivers/kernelsu/extension/kpm/bridge.h` mewajibkan **`SUKISU_KPM_ABI_VERSION 2`** (`MAGIC 0x53554b504d000002UL`), sedangkan biner `kpimg` di `~/SukiSU_patch/kpm/` masih versi ABI lama (v1).
  * **Solusi:** Ambil file **`kpimg` & `kptools-android` rilis terbaru (ABI v2)** dari repo resmi SukiSU-Nova, lalu jalankan ulang `./kptools-android -p -i Image -k kpimg -o oImage` pada `Image` yang sudah terkompilasi.

---

## Bagian 3: Perintah Kompilasi & Pengemasan (Referensi Cepat)

### 3.1. Kompilasi Kernel
```bash
cd ~/kernel_xiaomi_lavender
make O=out ARCH=arm64 lavender-perf_defconfig
make -j\$(nproc) O=out ARCH=arm64 \
    CC=clang \
    HOSTCFLAGS="-fcommon" \
    CLANG_TRIPLE=aarch64-linux-gnu- \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
    KCFLAGS="-w -fno-builtin-stpcpy"
```

### 3.2. Pengemasan ke AnyKernel3
```bash
cp out/arch/arm64/boot/Image.gz-dtb ~/AnyKernel3/ && \
cd ~/AnyKernel3 && \
zip -r9 /sdcard/Download/Stormbreaker-SukiSU-SUSFS-lavender.zip * -x .git README.md *placeholder
```
