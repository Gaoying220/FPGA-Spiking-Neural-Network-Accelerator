# Data and experiment scope

## Laboratory visual–tactile records

- Classes, in fusion output order: metal, wood, paper, cloth, glass.
- Sensor: Paxini S2015 Elite. Each CSV row contains a timestamp, reported global XYZ and 52 local XYZ triplets. The release does not assign an unverified physical unit to raw sensor integers.
- Tactile selection: metal_7, wood_6, paper_6, cloth_1 and glass_1, seven captures each. Captures 1–5 train; captures 6–7 validate. wood_5 captures are excluded.
- Resampling: a nominal 23-ms grid, using the preceding source observation. The cached arrays preserve the original data type and values.
- Windows: 64 frames, stride 8. There are 13091 training and 5272 selection-validation windows. Consecutive windows within a file overlap by 56 frames.
- Images: 596 training and 266 validation images, with exact paths and classes in `visual_split.json`. The excluded wood batch is not distributed here.
- Pairing: independently acquired records paired by material class. Training may resample its visual partner; `validation_pairing.npz` fixes every validation partner. These are not synchronized specimen-level observations.
- Vision embeddings: frozen eight-dimensional visual representations from the selected original visual run. `classes` in the embedding archive records the visual-label order; use the string class names rather than assuming it equals the fusion output order.
- Model selection: epoch 14 according to the composite score defined in the paper. Floating-point window validation is 97.9704%; integer deployment-reference validation is 5163/5272, 97.9325%.

## Public image datasets

MNIST and Fashion-MNIST each use the official 60000/10000 training/test partitions. The 60000 training images are split into 55000 training and 5000 validation images with seed 20261102 and 500 validation images per class. The included NPZ files retain the selected indices.

The release provides official URLs, original checksums and dataset references. Official archive files are not rehosted. `evaluate_images.py --download` downloads the test split and verifies SHA-256 before using it. See each dataset's original publisher for its terms.

The image models have 784 inputs, 48 hidden neurons, 10 outputs, INT8 weights and 32 model steps. The exact hardware-matched software protocol uses three xorshift32 lanes, the high nine bits, joint active-lane rejection of candidates at or above 510, and seed `20263102 + official_test_index`. Its full-test results are 96.95% for MNIST and 86.79% for Fashion-MNIST. The original training/validation RNG protocol is distinct; a training curve is not a full-test hardware accuracy curve.

MNIST training has 30 epochs with QAT at epochs 21–30 and selects epoch 27. Fashion-MNIST has 40 epochs with 15 QAT epochs and selects using its stored validation result. The original histories and model-selection records are stored under `experiments/`.

## Verification coverage

Fusion integer validation uses the raw tactile records, stored visual embeddings, fixed class-level pairing and exported model parameters. Full CNN retraining and A733–FPGA board deployment require external dependencies. The repository contains no synchronized specimen-level accuracy dataset, raw logs for the preliminary physical check or board power-rail measurements. Power evidence consists of Vivado estimates under the conditions described in `REPRODUCING.md`.

## Provenance

`provenance.json` maps each selected artifact to its original workspace-relative source and hash. Workstation path redaction is distinguished from byte-identical copying and lossless array extraction. The separate final manifest hashes all release files. Derived software checks are written to `verification/` and do not replace original experiment logs under `reports/`.
