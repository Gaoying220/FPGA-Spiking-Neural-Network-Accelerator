"""Check frozen release hashes and data-split identities without running experiments."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]


def main():
    manifest = json.loads((ROOT / "MANIFEST.json").read_text(encoding="utf-8"))
    for item in manifest["files"]:
        path = ROOT / item["file"]
        if path.stat().st_size != item["bytes"]:
            raise AssertionError(f"File size differs: {item['file']}")
        checksum = hashlib.sha256(path.read_bytes()).hexdigest()
        if checksum != item["sha256"]:
            raise AssertionError(f"File checksum differs: {item['file']}")
    tactile = json.loads((ROOT / "data/fusion/tactile_split.json").read_text(encoding="utf-8"))
    assert len(tactile["train"]) == 25 and len(tactile["validation"]) == 10
    assert not set(tactile["train"]).intersection(tactile["validation"])
    visual = json.loads((ROOT / "data/fusion/visual_split.json").read_text(encoding="utf-8"))
    train_files = {row["path"] for row in visual["images"]["train"]}
    validation_files = {row["path"] for row in visual["images"]["val"]}
    assert len(train_files) == 596 and len(validation_files) == 266
    assert not train_files.intersection(validation_files)
    assert all((ROOT / path).is_file() for path in train_files | validation_files)
    with np.load(ROOT / "data/fusion/processed/vision_embeddings.npz", allow_pickle=False) as embeddings, \
            np.load(ROOT / "data/fusion/processed/validation_pairing.npz", allow_pickle=False) as pairing:
        fusion_classes = ["metal", "wood", "paper", "cloth", "glass"]
        visual_labels = np.array([fusion_classes.index(str(embeddings["classes"][label]))
                                  for label in embeddings["val_labels"]])
        assert np.array_equal(visual_labels[pairing["visual_indices"]], pairing["tactile_labels"])
    for side, expected in (("train", 13091), ("val", 5272)):
        with np.load(ROOT / f"data/fusion/processed/{side}_index.npz", allow_pickle=False) as index:
            assert len(index["labels"]) == len(index["starts"]) == len(index["files"]) == expected
    for name in ("mnist", "fashion_mnist"):
        with np.load(ROOT / f"data/{name}/split_seed20261102.npz", allow_pickle=False) as split:
            assert len(split["train"]) == 55000 and len(split["validation"]) == 5000
            assert np.array_equal(np.sort(np.concatenate((split["train"], split["validation"]))), np.arange(60000))
    assert all(item["bytes"] < 100 * 2**20 for item in manifest["files"])
    print(f"RELEASE_INTEGRITY_PASS files={len(manifest['files'])} tactile_captures=35 visual_images=862 split_overlap=0")


if __name__ == "__main__":
    main()
