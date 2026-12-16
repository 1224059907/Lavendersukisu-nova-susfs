import os
import re

def fix_selinux_hooks():
    path = "security/selinux/hooks.c"
    if not os.path.exists(path):
        print(f"[!] File tidak ditemukan: {path}")
        return

    with open(path, "r") as f:
        content = f.read()

    orig_content = content

    # 1. Hapus deklarasi extern ksu_hide_setprocattr (baik di dalam #ifdef maupun berdiri sendiri)
    content = re.sub(
        r'#ifdef CONFIG_KSU_SUSFS\s*extern\s+int\s+ksu_hide_setprocattr\s*\([^;]*\);\s*#endif\s*',
        '',
        content
    )
    content = re.sub(
        r'^\s*extern\s+int\s+ksu_hide_setprocattr\s*\([^;]*\);\s*\n',
        '',
        content,
        flags=re.MULTILINE
    )

    # 2. Hapus blok pemanggilan ksu_hide_setprocattr di dalam selinux_setprocattr()
    # Menangani pola if (ksu_hide_setprocattr(...)) { return ...; } atau pemanggilan tunggal
    content = re.sub(
        r'#ifdef CONFIG_KSU_SUSFS[\s\S]*?ksu_hide_setprocattr[\s\S]*?#endif\s*',
        '',
        content
    )
    content = re.sub(
        r'^\s*if\s*\(\s*ksu_hide_setprocattr\s*\([^)]*\)\s*\)\s*(?:\{[^}]*\}|[^\n]*\n)',
        '',
        content,
        flags=re.MULTILINE
    )
    content = re.sub(
        r'^\s*ksu_hide_setprocattr\s*\([^;]*\);\s*\n',
        '',
        content,
        flags=re.MULTILINE
    )

    if content != orig_content:
        with open(path, "w") as f:
            f.write(content)
        print(f"[+] Berhasil membersihkan ksu_hide_setprocattr di {path}")
    else:
        print(f"[-] Tidak ada perubahan pada {path} (sudah bersih atau pola berbeda)")

def fix_proc_cmdline():
    path = "fs/proc/cmdline.c"
    rej_path = "fs/proc/cmdline.c.rej"

    if not os.path.exists(path):
        print(f"[!] File tidak ditemukan: {path}")
        return

    with open(path, "r") as f:
        content = f.read()

    if "CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG" in content:
        print(f"[-] {path} sudah memiliki blok SuSFS cmdline.")
    else:
        # Sertakan header susfs jika belum ada
        if "linux/susfs.h" not in content and "linux/susfs_def.h" not in content:
            content = '#include <linux/susfs.h>\n' + content

        # Blok kode SuSFS standar untuk cmdline_proc_show
        susfs_block = """
#ifdef CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
\tif (!susfs_spoof_cmdline_or_bootconfig(m)) {
\t\tseq_putc(m, '\\n');
\t\treturn 0;
\t}
#endif
"""
        # Cari pembuka fungsi cmdline_proc_show(struct seq_file *m, void *v) {
        pattern = r'(static\s+int\s+cmdline_proc_show\s*\([^)]*\)\s*\{)'
        if re.search(pattern, content):
            content = re.sub(pattern, r'\1' + susfs_block, content, count=1)
            with open(path, "w") as f:
                f.write(content)
            print(f"[+] Berhasil menyisipkan blok SuSFS ke {path}")
        else:
            print(f"[!] Gagal menemukan fungsi cmdline_proc_show di {path}")

    if os.path.exists(rej_path):
        os.remove(rej_path)
        print(f"[+] Menghapus file sisa konflik: {rej_path}")

if __name__ == "__main__":
    fix_selinux_hooks()
    fix_proc_cmdline()
