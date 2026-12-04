"""Evaluate the saved integer image model using the exact deployed PRNG protocol."""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
from pathlib import Path
import struct
import sys
import urllib.request

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "software"))
from image_reference import hardware_events, integer_reference


def download(provenance, directory):
    directory.mkdir(parents=True, exist_ok=True)
    for item in provenance["files"]:
        if not item["file"].startswith("t10k"):
            continue
        target = directory / item["file"]
        if not target.exists():
            print("Downloading", item["url"], flush=True)
            with urllib.request.urlopen(item["url"], timeout=120) as response:
                content = response.read()
            if hashlib.sha256(content).hexdigest() != item["sha256"]:
                raise ValueError("Downloaded data checksum mismatch")
            target.write_bytes(content)
        if hashlib.sha256(target.read_bytes()).hexdigest() != item["sha256"]:
            raise ValueError(f"Dataset checksum differs: {target.name}")


def read_test(directory):
    def read(name):
        path = directory / name
        return path.read_bytes() if path.exists() else gzip.decompress(path.with_suffix(path.suffix + ".gz").read_bytes())
    images = read("t10k-images-idx3-ubyte")
    labels = read("t10k-labels-idx1-ubyte")
    magic, count, rows, columns = struct.unpack(">IIII", images[:16])
    label_magic, label_count = struct.unpack(">II", labels[:8])
    assert (magic, label_magic, count, label_count, rows, columns) == (2051, 2049, 10000, 10000, 28, 28)
    assert len(images) == 16 + count * 784 and len(labels) == 8 + count
    return (np.frombuffer(images, dtype=np.uint8, offset=16).reshape(count, 784),
            np.frombuffer(labels, dtype=np.uint8, offset=8))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", choices=["mnist", "fashion_mnist"])
    parser.add_argument("--data-dir", type=Path)
    parser.add_argument("--download", action="store_true")
    parser.add_argument("--limit", type=int, default=10000)
    parser.add_argument("--batch-size", type=int, default=128)
    args = parser.parse_args()
    if not 0 < args.limit <= 10000 or args.batch_size <= 0:
        parser.error("Invalid limit or batch size")
    data = ROOT / "data" / args.dataset
    provenance = json.loads((data / "provenance.json").read_text(encoding="utf-8"))
    directory = args.data_dir or data / "downloaded"
    if args.download:
        download(provenance, directory)
    images, labels = read_test(directory)
    parameters = dict(np.load(ROOT / "models" / args.dataset / "weights_int8.npz"))
    expected = np.load(data / "hardware_encoder_predictions.npy")
    predictions = []
    for offset in range(0, args.limit, args.batch_size):
        stop = min(offset + args.batch_size, args.limit)
        seeds = np.arange(20263102 + offset, 20263102 + stop, dtype=np.uint32)
        events, _ = hardware_events(images[offset:stop], seeds, steps=32)
        scores, _, _, _ = integer_reference(events, parameters)
        batch_predictions = scores.argmax(axis=1)
        if not np.array_equal(batch_predictions, expected[offset:stop]):
            raise AssertionError(f"Saved predictions differ at offset {offset}")
        predictions.extend(batch_predictions.tolist())
        print(f"IMAGE_RELEASE_PROGRESS dataset={args.dataset} images={stop}/{args.limit}", flush=True)
    correct = int(np.count_nonzero(np.asarray(predictions) == labels[:args.limit]))
    if args.limit == 10000:
        assert correct == (9695 if args.dataset == "mnist" else 8679)
    result = {"status": "PASS", "dataset": args.dataset, "images": args.limit, "correct": correct,
              "accuracy": correct / args.limit, "saved_predictions_exact": True,
              "seed_rule": "20263102 + zero-based official test index", "scope": "Integer software evaluation; not RTL or board testing."}
    output = ROOT / "verification"
    output.mkdir(exist_ok=True)
    (output / f"{args.dataset}_reproduction.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(f"IMAGE_RELEASE_PASS dataset={args.dataset} correct={correct}/{args.limit} accuracy={correct / args.limit:.4%}", flush=True)


if __name__ == "__main__":
    main()
