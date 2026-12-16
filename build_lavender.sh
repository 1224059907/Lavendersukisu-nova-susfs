#!/usr/bin/env bash
set -e

KERNEL_DIR="$HOME/kernel"
ANYKERNEL_DIR="$HOME/AnyKernel3"
DEFCONFIG="lavender-perf_defconfig"
ZIP_NAME="Stormbreaker-SukiSU-SUSFS-lavender.zip"

cd "$KERNEL_DIR"

echo "=== [1/4] Menerapkan Perbaikan Kode Otomatis (Python) ==="
python3 - << 'EOF'
import os
import re

# 1. Hapus ksu_hide_setprocattr di security/selinux/hooks.c
p_selinux = "security/selinux/hooks.c"
if os.path.exists(p_selinux):
    s = open(p_selinux).read()
    orig = s
    s = re.sub(r'#ifdef CONFIG_KSU_SUSFS\s*extern\s+int\s+ksu_hide_setprocattr\s*\([^;]*\);\s*#endif\s*', '', s)
    s = re.sub(r'^\s*extern\s+int\s+ksu_hide_setprocattr\s*\([^;]*\);\s*\n', '', s, flags=re.MULTILINE)
    s = re.sub(r'#ifdef CONFIG_KSU_SUSFS[\s\S]*?ksu_hide_setprocattr[\s\S]*?#endif\s*', '', s)
    s = re.sub(r'^\s*if\s*\(\s*ksu_hide_setprocattr\s*\([^)]*\)\s*\)\s*(?:\{[^}]*\}|[^\n]*\n)', '', s, flags=re.MULTILINE)
    s = re.sub(r'^\s*ksu_hide_setprocattr\s*\([^;]*\);\s*\n', '', s, flags=re.MULTILINE)
    if s != orig:
        open(p_selinux, "w").write(s)
        print("[+] security/selinux/hooks.c dibersihkan.")

# 2. Perbaiki fs/proc/cmdline.c & hapus .rej
p_cmd = "fs/proc/cmdline.c"
if os.path.exists(p_cmd):
    s = open(p_cmd).read()
    if "CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG" not in s:
        if "linux/susfs.h" not in s:
            s = '#include <linux/susfs.h>\n' + s
        block = r"""
#ifdef CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
	extern void susfs_spoof_cmdline_or_bootconfig(struct seq_file *m);
	extern struct static_key_false susfs_is_fake_cmdline_or_bootconfig_buffer_set;
	if (static_key_enabled(&susfs_is_fake_cmdline_or_bootconfig_buffer_set)) {
		susfs_spoof_cmdline_or_bootconfig(m);
		seq_putc(m, '\n');
		return 0;
	}
#endif
"""
        s = re.sub(r'(static\s+int\s+cmdline_proc_show\s*\([^)]*\)\s*\{)', lambda m: m.group(1) + block, s, count=1)
        open(p_cmd, "w").write(s)
        print("[+] fs/proc/cmdline.c diperbarui.")
if os.path.exists("fs/proc/cmdline.c.rej"):
    os.remove("fs/proc/cmdline.c.rej")

# 3. Pengaman NULL pointer strscpy di fs/susfs.c
p_susfs = "fs/susfs.c"
if os.path.exists(p_susfs):
    s = open(p_susfs).read()
    safe_macro = """
static inline ssize_t susfs_safe_strscpy(char *dest, const char *src, size_t count) {
	if (!dest || !src)
		return 0;
	return strscpy(dest, src, count);
}
#undef strscpy
#define strscpy susfs_safe_strscpy
"""
    if "susfs_safe_strscpy" not in s:
        idx = s.rfind("#include")
        line_end = s.find("\n", idx) + 1
        s = s[:line_end] + safe_macro + s[line_end:]
        open(p_susfs, "w").write(s)
        print("[+] Pengaman susfs_safe_strscpy ditambahkan ke fs/susfs.c.")

# 4. Stub ksu_get_ksym_size di tiny_trampoline.h saat CONFIG_KALLSYMS mati
p_tramp = "drivers/kernelsu/hook/arm64/tiny_trampoline.h"
if os.path.exists(p_tramp):
    s = open(p_tramp).read()
    stub = "#ifndef CONFIG_KALLSYMS\nstatic inline size_t ksu_get_ksym_size(uintptr_t addr, size_t retfail) { return retfail; }\n#endif\n"
    if "static inline size_t ksu_get_ksym_size" not in s:
        s = s.replace("#include", stub + "#include", 1)
        open(p_tramp, "w").write(s)
        print("[+] Stub ksu_get_ksym_size ditambahkan ke tiny_trampoline.h.")

# 5. Bungkus drivers/gpu/msm/kgsl_trace.c dengan #ifdef CONFIG_TRACING
p_kgsl = "drivers/gpu/msm/kgsl_trace.c"
if os.path.exists(p_kgsl):
    s = open(p_kgsl).read()
    if not s.startswith("#ifdef CONFIG_TRACING"):
        open(p_kgsl, "w").write("#ifdef CONFIG_TRACING\n" + s + "\n#endif\n")
        print("[+] drivers/gpu/msm/kgsl_trace.c dibungkus #ifdef CONFIG_TRACING.")
EOF

echo "=== [2/4] Mengatur Konfigurasi Defconfig ==="
CFG_FILE="arch/arm64/configs/$DEFCONFIG"
if ! grep -q "CONFIG_KSU_SUSFS_INLINE_HOOK=y" "$CFG_FILE"; then
cat << 'EOF' >> "$CFG_FILE"

# SukiSU Core (Tanpa KPM)
CONFIG_KSU=y
CONFIG_KSU_TAMPER_SYSCALL_TABLE=n
CONFIG_KPM=n

# SuSFS v2.4.0 Core & Fitur Hiding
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
EOF
fi

echo "=== [3/4] Memulai Kompilasi Kernel ==="
export ARCH=arm64
export SUBARCH=arm64

make O=out ARCH=arm64 "$DEFCONFIG"

make -j$(nproc) O=out ARCH=arm64 \
    CC=clang \
    HOSTCFLAGS="-fcommon" \
    CLANG_TRIPLE=aarch64-linux-gnu- \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
    KCFLAGS="-w -fno-builtin-stpcpy -Wno-incompatible-function-pointer-types -Wno-error"

echo "=== [4/4] Menyalin & Mengemas Hasil Build ==="
cp -f out/arch/arm64/boot/Image.gz-dtb /sdcard/Download/
echo "[+] Image.gz-dtb tersalin ke /sdcard/Download/Image.gz-dtb"

if [ -d "$ANYKERNEL_DIR" ]; then
    cp -f out/arch/arm64/boot/Image.gz-dtb "$ANYKERNEL_DIR/"
    cd "$ANYKERNEL_DIR"
    zip -r9 "/sdcard/Download/$ZIP_NAME" * -x .git README.md *placeholder
    echo "[+] Paket flashable ZIP tersimpan di /sdcard/Download/$ZIP_NAME"
fi
