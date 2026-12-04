# Reproducing the released results

## Software environment

The original experiments used Python with NumPy 2.2.5, PyTorch 2.5.1, torchvision 0.20.1 and Pillow 11.1.0. CPU evaluation is sufficient. The minimal checks require NumPy and PyTorch; training image models additionally requires the packages in `requirements-training.txt`. No GPU or A733 SDK is needed for integer software validation.

Run all commands from the repository root.

## Integrity and raw-data recovery

```text
python scripts/verify_release.py
python scripts/verify_fusion.py --check-raw
```

The first command verifies every frozen file hash and checks disjoint file-level splits and array dimensions. The second resamples all 35 original tactile CSVs, compares every resulting frame with the compressed cached arrays, regenerates feature codes from the selected normalization parameters, adds the fixed visual partner codes, and compares all 26360 fusion class scores with the saved integer reference. Expected result: `FUSION_RELEASE_PASS correct=5163/5272`.

For a shorter smoke check, use `python scripts/verify_fusion.py --limit 32`. Only the full 5272-window result supports the reported validation number.

## Image accuracy

```text
python scripts/evaluate_images.py mnist --download
python scripts/evaluate_images.py fashion_mnist --download
```

Expected full-test results: 9695/10000 and 8679/10000. The original exported integer parameters and the original encoder/recurrence functions are used. The scripts compare all predictions against the saved full-test arrays. These are software checks, not full-dataset RTL simulations.

To use official IDX files already downloaded on your machine:

```text
python scripts/evaluate_images.py mnist --data-dir PATH_TO_MNIST_RAW
python scripts/evaluate_images.py fashion_mnist --data-dir PATH_TO_FASHION_RAW
```

The reader accepts uncompressed IDX files or the corresponding `.gz` archives. Use `--limit 64` for a quick test. The `--download` path verifies recorded SHA-256; externally supplied files are checked for valid IDX structure and official sample dimensions.

## RTL checks with Icarus Verilog

Install Icarus Verilog and put `iverilog` and `vvp` on PATH. Set `--vivado-home` to the Vivado version directory containing `data/verilog/src`. The scripts read the DSP48E1 and `glbl` simulation models from that installation.

```text
python scripts/run_rtl.py mnist --vivado-home PATH_TO_VIVADO_VERSION --suite rtl35
python scripts/run_rtl.py fashion_mnist --vivado-home PATH_TO_VIVADO_VERSION --suite rtl35
python scripts/run_rtl.py mnist --vivado-home PATH_TO_VIVADO_VERSION --suite continuous10
python scripts/run_rtl.py fashion_mnist --vivado-home PATH_TO_VIVADO_VERSION --suite continuous10
```

The 35-case suite checks events, per-tile currents, neuron states, final class scores, predictions and cycle counts. `--samples 2` makes it a shorter smoke check. The continuous10 suite uses the ten-image power workload as an RTL check. It does not reproduce a routed netlist or create a new SAIF power estimate. Verification output is written separately under `verification/`.

## Training records and new image runs

Selected histories and measured results are frozen under `experiments/`. Optional image training entry points retain the original code and use their own adjacent `data/` and `results/` directories:

```text
python software/training/mnist/mnist_snn.py --encoding poisson --steps 32 --epochs 30 --qat-epochs 10 --seed 20261102 --threads 4
python software/training/fashion_mnist/mnist_snn.py --encoding poisson --steps 32 --epochs 40 --qat-epochs 15 --seed 20261102 --threads 4
```

These commands train new models and retain the exported weights under `models/`. The recorded accuracy checks use those exported weights. Retraining results may vary with library and platform versions. These entry points cover the image models; full fusion/CNN training and A733/Loongson integration require external components.

## Resource, timing and power records

The original reports and activity files are under `reports/`. Image designs use a 7.000-ns internal clock constraint; the fusion core uses 10 ns. The implemented 45-DSP structures use default placement/routing without an extra physical-optimization stage. The memory path changes in this release do not alter arithmetic or stored ROM words; a fresh implementation on another tool version need not reproduce identical placement or power values.

Power estimates use post-route functional switching activity without SDF. Saved SAIF files and Vivado reports document the original analysis; rerunning it also requires routed checkpoints/netlists, which are not included. The SoC activity holds the CPU in reset and leaves the raw force frontend idle.
