#!/usr/bin/env python3
"""Check your machine and print which files to download and how to start the model.

    python scripts/check.py

Reads GPU memory (NVIDIA via nvidia-smi, Apple Silicon via unified memory), system RAM and free disk.
Only reads; changes nothing. Recommendations follow the model card's "Which quant should I pick?" table.
"""
import ctypes
import os
import platform
import shutil
import subprocess

# file sizes in GB, from the Hugging Face file list
QUANTS = {"Q8_0": 39.6, "Q6_K": 30.5, "Q4_K_M": 22.0, "IQ4_XS": 19.7, "Q3_K_M": 17.4, "IQ2_XS": 14.7, "IQ2_XXS": 13.7}
ENGRAMS = {"q8": ("Q8_0, recommended", 21.8), "q5": ("Q5_1, middle", 15.4), "iq4": ("IQ4_NL, smallest", 11.5)}


def ram_gb():
    system = platform.system()
    try:
        if system == "Linux":
            for line in open("/proc/meminfo"):
                if line.startswith("MemTotal:"):
                    return int(line.split()[1]) / 1024 / 1024
        if system == "Darwin":
            return int(subprocess.check_output(["sysctl", "-n", "hw.memsize"])) / 1024 ** 3
        if system == "Windows":
            class MS(ctypes.Structure):
                _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong), ("ullTotalPhys", ctypes.c_ulonglong),
                            ("ullAvailPhys", ctypes.c_ulonglong), ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                            ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong), ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]
            m = MS(); m.dwLength = ctypes.sizeof(MS)
            ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m))
            return m.ullTotalPhys / 1024 ** 3
    except Exception:
        pass
    return None


def gpu():
    """(name, vram_gb, unified) or (None, 0, False)."""
    if shutil.which("nvidia-smi"):
        try:
            out = subprocess.check_output(["nvidia-smi", "--query-gpu=name,memory.total", "--format=csv,noheader,nounits"], text=True)
            rows = [r.rsplit(",", 1) for r in out.strip().splitlines() if r.strip()]
            return " + ".join(r[0].strip() for r in rows), sum(float(r[1]) for r in rows) / 1024, False
        except Exception:
            pass
    if platform.system() == "Darwin" and platform.machine() == "arm64":
        return "Apple Silicon (shares RAM with the CPU)", 0, True
    return None, 0, False


def pick(vram, ram, unified):
    """Return (quant, extra_flags, engram_key, note)."""
    if unified:  # Mac: model and engram table both live in the same memory
        for q, size in QUANTS.items():
            for e in ("q8", "q5", "iq4"):
                if size + ENGRAMS[e][1] + 10 <= ram:
                    return q, "", e, "Model and engram table share your Mac's memory; at least 10 GB is left for macOS and apps."
        return None, "", "iq4", "Not enough memory: you need about 36 GB of RAM for the smallest setup (IQ2_XXS + IQ4_NL)."
    table = [(48, "Q8_0", ""), (32, "Q6_K", ""), (24, "Q4_K_M", ""), (20, "IQ4_XS", ""), (16, "Q3_K_M", "--n-cpu-moe 8"), (12, "IQ2_XS", "")]
    quant, flags = None, ""
    for need, q, f in table:
        if vram >= need:
            quant, flags = q, f
            break
    if quant is None:
        if vram >= 8 and ram >= 48:
            quant, flags = "Q4_K_M", "--n-cpu-moe 99"
        else:
            quant, flags = "IQ2_XXS", "--n-cpu-moe 99" if vram else ""
    on_cpu = QUANTS[quant] if (not vram or "99" in flags) else 0
    engram = next((e for e in ("q8", "q5", "iq4") if ENGRAMS[e][1] + on_cpu + 8 <= ram), "iq4")
    note = "" if vram else "No supported GPU found: it will run on the CPU only, which works but is slow."
    if ram < ENGRAMS[engram][1] + on_cpu + 8:
        note += " Your RAM is below the comfortable minimum; expect swapping. Close other apps or use a machine with more RAM."
    return quant, flags, engram, note.strip()


def models_dir():
    """MODELS_DIR from the environment, else the repo's .env, else ./models."""
    if os.environ.get("MODELS_DIR"):
        return os.environ["MODELS_DIR"]
    env = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".env")
    try:
        for line in open(env):
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            if key.strip() == "MODELS_DIR":
                return value.strip().strip('"').strip("'")
    except OSError:
        pass
    return "models"


def disk_probe(path):
    """The folder whose filesystem holds `path`; nearest existing parent if it doesn't exist yet."""
    probe = os.path.abspath(path)
    while not os.path.isdir(probe):
        parent = os.path.dirname(probe)
        if parent == probe:
            break
        probe = parent
    return probe


def main():
    ram = ram_gb()
    name, vram, unified = gpu()
    where = models_dir()
    free = shutil.disk_usage(disk_probe(where)).free / 1024 ** 3
    print("awesome-free-fable · machine check\n")
    print(f"  GPU        : {name or 'none found'}" + (f" ({vram:.0f} GB VRAM)" if vram else ""))
    print(f"  RAM        : {ram:.0f} GB" if ram else "  RAM        : unknown")
    print(f"  Free disk  : {free:.0f} GB (in {where})\n")
    if ram is None:
        print("Couldn't read your RAM. Use the table in the README instead.")
        return
    quant, flags, engram, note = pick(vram, ram, unified)
    if quant is None:
        print(note)
        return
    need_disk = QUANTS[quant] + ENGRAMS[engram][1] + 2
    print(f"  ✅ Model file  : {quant} ({QUANTS[quant]} GB)")
    print(f"  ✅ Engram file : {ENGRAMS[engram][0]} ({ENGRAMS[engram][1]} GB, stays in RAM)")
    if flags:
        print(f"  ✅ Extra flag  : {flags}")
    if note:
        print(f"\n  ℹ️  {note}")
    if free < need_disk:
        print(f"\n  ⚠️  You need about {need_disk:.0f} GB free disk; you have {free:.0f} GB. Free up space first.")
    win = platform.system() == "Windows"
    dl = "scripts\\download.ps1" if win else "bash scripts/download.sh"
    st = "scripts\\start.ps1" if win else "bash scripts/start.sh"
    print("\nNext:")
    print(f"  1. {dl} {quant} {engram}")
    print(f"  2. {st} {quant} {engram}" + (f" {flags}" if flags else ""))
    print("  3. Open http://127.0.0.1:8091 in your browser, or connect VS Code (README, Step 5).")


if __name__ == "__main__":
    main()
