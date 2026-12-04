"""Run the relocated image testbenches with the user's installed Vivado primitive models."""
from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", choices=["mnist", "fashion_mnist"])
    parser.add_argument("--vivado-home", type=Path, required=True)
    parser.add_argument("--suite", choices=["rtl35", "continuous10"], default="rtl35")
    parser.add_argument("--samples", type=int, default=35)
    args = parser.parse_args()
    compiler, runtime = shutil.which("iverilog"), shutil.which("vvp")
    if not compiler or not runtime:
        parser.error("Put Icarus Verilog's iverilog and vvp on PATH")
    models = args.vivado_home / "data/verilog/src"
    if not (models / "unisims/DSP48E1.v").exists():
        parser.error("--vivado-home must be the Vivado version directory containing data/verilog/src")
    hardware = ROOT / "hardware" / args.dataset
    output = ROOT / "verification" / args.dataset
    output.mkdir(parents=True, exist_ok=True)
    top = "tb_mnist_extended" if args.suite == "rtl35" else "tb_mnist_power"
    executable = output / (args.suite + ".vvp")
    command = [compiler, "-g2012", "-Irtl", "-Isim/fresh35_vectors", "-Isim",
               "-s", top, "-s", "glbl", "-o", str(executable)]
    if args.suite == "rtl35":
        command.append("-Ptb_mnist_extended.CLOCK_PERIOD_NS=7.0")
    command += [str(path.relative_to(hardware)) for path in sorted((hardware / "rtl").glob("*.sv"))]
    command += [f"sim/{top}.sv", str(models / "unisims/DSP48E1.v"), str(models / "glbl.v")]
    with (output / (args.suite + "_compile.log")).open("w", encoding="utf-8") as log:
        subprocess.run(command, cwd=hardware, stdout=log, stderr=subprocess.STDOUT, check=True)
    if args.suite == "rtl35" and not 1 <= args.samples <= 35:
        parser.error("--samples must be between 1 and 35")
    stimulus = [f"+SAMPLES={args.samples}", "+OFFSET=0", "+STALLS=0"] if args.suite == "rtl35" else []
    log_path = output / (args.suite + ".log")
    with log_path.open("w", encoding="utf-8") as log:
        subprocess.run([runtime, "-n", str(executable), *stimulus], cwd=hardware,
                       stdout=log, stderr=subprocess.STDOUT, timeout=300, check=True)
    lines = log_path.read_text(encoding="utf-8").splitlines()
    required = "MNIST35_ALL_PASS" if args.suite == "rtl35" else "POWER_ACTIVE_PASS"
    if not any(required in line for line in lines):
        raise AssertionError("Simulation exited without its completion marker")
    print("\n".join(lines[-8:]))
    print("Saved", log_path.relative_to(ROOT))


if __name__ == "__main__":
    main()
