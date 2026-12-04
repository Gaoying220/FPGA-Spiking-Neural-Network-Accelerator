"""Recompute the released fusion validation from force frames, embeddings and weights."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "software"))
from fusion_reference import evaluate_codes, read_capture, statistics_codes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--limit", type=int)
    parser.add_argument("--check-raw", action="store_true")
    args = parser.parse_args()
    if args.limit is not None and args.limit <= 0:
        parser.error("--limit must be positive")
    torch.set_num_threads(4)
    data = ROOT / "data/fusion"
    split = json.loads((data / "tactile_split.json").read_text(encoding="utf-8"))
    if args.check_raw:
        for side, section in (("train", "train"), ("val", "validation")):
            cached = np.load(data / "processed" / f"{side}_frames.npz")["frames"]
            offset = 0
            for filename, expected in split[section].items():
                frames, stats = read_capture(data / "raw/tactile" / filename)
                if stats["window_count"] != expected["window_count"]:
                    raise AssertionError(f"Window count differs: {filename}")
                if not np.array_equal(frames, cached[offset:offset + len(frames)]):
                    raise AssertionError(f"Resampling differs: {filename}")
                offset += len(frames)
            if offset != len(cached):
                raise AssertionError("Raw/cached frame coverage differs")
        print("RAW_FORCE_PASS captures=35 sampling_ms=23", flush=True)
    parameters = dict(np.load(ROOT / "models/fusion/weights_int8.npz"))
    normalization = np.load(ROOT / "models/fusion/normalization.npz")
    metadata = np.load(data / "processed/val_index.npz")
    pairing = np.load(data / "processed/validation_pairing.npz")
    vision = np.load(data / "processed/vision_embeddings.npz")
    reference = np.load(data / "references/validation_integer.npz")
    count = len(metadata["labels"]) if args.limit is None else min(args.limit, len(metadata["labels"]))
    assert np.array_equal(metadata["labels"], pairing["tactile_labels"])
    assert np.array_equal(metadata["files"], pairing["tactile_files"])
    assert np.array_equal(vision["val_files"][pairing["visual_indices"]], pairing["visual_files"])
    frames = np.load(data / "processed/val_frames.npz")["frames"]
    visual_q8 = np.rint(np.clip((vision["val_embeddings"] - vision["median"]) / vision["scale"], -1, 1) * 256).astype(np.int16)
    magnitude = np.abs(visual_q8.astype(np.int64))
    levels = sum((magnitude >= threshold).astype(np.uint8) for threshold in (43, 128, 213))
    visual_codes = np.where(levels > 0, 8 + 4 * (visual_q8 < 0) + 3 - levels, 0).astype(np.uint8)
    all_scores = []
    for offset in range(0, count, 256):
        stop = min(offset + 256, count)
        indices = metadata["starts"][offset:stop, None] + np.arange(64)
        codes = np.zeros((stop - offset, 64, 36), dtype=np.uint8)
        codes[:, :, :26] = statistics_codes(frames[indices], normalization["median"], normalization["scale"])
        codes[:, :, 28:] = visual_codes[pairing["visual_indices"][offset:stop], None, :]
        scores = evaluate_codes(codes, parameters)
        if not np.array_equal(scores, reference["logits"][offset:stop]):
            raise AssertionError(f"Fusion score mismatch at offset {offset}")
        all_scores.append(scores)
        print(f"FUSION_RELEASE_PROGRESS windows={stop}/{count} scores_exact={stop * 5}", flush=True)
    scores = np.concatenate(all_scores)
    predictions = scores.argmax(axis=1)
    assert np.array_equal(predictions, reference["predictions"][:count])
    correct = int(np.count_nonzero(predictions == metadata["labels"][:count]))
    result = {"status": "PASS", "samples": count, "correct": correct, "accuracy": correct / count,
              "all_class_scores_exact": True, "raw_captures_checked": args.check_raw,
              "scope": "Integer software on class-paired checkpoint-selection validation; not an independent specimen test."}
    output = ROOT / "verification"
    output.mkdir(exist_ok=True)
    (output / "fusion_reproduction.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    if count == 5272:
        assert correct == 5163
    print(f"FUSION_RELEASE_PASS correct={correct}/{count} accuracy={correct / count:.7%} scores={scores.size}", flush=True)


if __name__ == "__main__":
    main()
