from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
import random
import struct
import time
import urllib.request
from pathlib import Path

import numpy as np
import torch
from torch import nn
from torch.nn import functional as functional


ROOT = Path(__file__).resolve().parent
SEED = 20261102
DATASET = "Fashion-MNIST"
CLASS_NAMES = ["T-shirt/top", "Trouser", "Pullover", "Dress", "Coat", "Sandal", "Shirt", "Sneaker", "Bag", "Ankle boot"]
FILES = {
    "train-images-idx3-ubyte.gz": "8d4fb7e6c68d591d4c3dfef9ec88bf0d",
    "train-labels-idx1-ubyte.gz": "25c81989df183df01b3e8a0aad5dffbe",
    "t10k-images-idx3-ubyte.gz": "bef4ecab320f06d8554ea6380940ec79",
    "t10k-labels-idx1-ubyte.gz": "bb300cfdad3c16e7a12a480ee83cd310",
}


def write_json(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding="utf-8")


def digest(path, algorithm="sha256"):
    return hashlib.new(algorithm, Path(path).read_bytes()).hexdigest()


def seed_all(seed=SEED, threads=4):
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.set_num_threads(threads)


def prepare_data():
    raw = ROOT / "data" / DATASET / "raw"
    raw.mkdir(parents=True, exist_ok=True)
    manifest = []
    for filename, expected in FILES.items():
        path = raw / filename
        url = "https://raw.githubusercontent.com/zalandoresearch/fashion-mnist/master/data/fashion/" + filename
        if not path.exists():
            print("Downloading", url, flush=True)
            temporary = path.with_suffix(".download")
            with urllib.request.urlopen(url, timeout=120) as response:
                temporary.write_bytes(response.read())
            if digest(temporary, "md5") != expected:
                raise ValueError("Fashion-MNIST checksum mismatch: " + filename)
            temporary.replace(path)
        if digest(path, "md5") != expected:
            raise ValueError("Fashion-MNIST checksum mismatch: " + filename)
        uncompressed = path.with_suffix("")
        content = gzip.decompress(path.read_bytes())
        if not uncompressed.exists():
            uncompressed.write_bytes(content)
        if uncompressed.read_bytes() != content:
            raise ValueError("Decompressed IDX differs: " + filename)
        manifest.append({"file": filename, "url": url, "bytes": path.stat().st_size,
                         "md5": expected, "sha256": digest(path)})
    train_images, train_labels = read_idx(raw, "train")
    test_images, test_labels = read_idx(raw, "t10k")
    if train_images.shape != (60000, 784) or test_images.shape != (10000, 784):
        raise ValueError("Unexpected official Fashion-MNIST dimensions")
    if not np.array_equal(np.bincount(train_labels), np.full(10, 6000)) or not np.array_equal(np.bincount(test_labels), np.full(10, 1000)):
        raise ValueError("Official Fashion-MNIST class counts differ")
    split_path = ROOT / "data" / "split_seed20261102.npz"
    if not split_path.exists():
        generator = np.random.default_rng(SEED)
        train_indices, validation_indices = [], []
        for label in range(10):
            indices = np.flatnonzero(train_labels == label)
            generator.shuffle(indices)
            validation_indices.extend(indices[:500])
            train_indices.extend(indices[500:])
        train_indices = np.array(sorted(train_indices), dtype=np.int64)
        validation_indices = np.array(sorted(validation_indices), dtype=np.int64)
        np.savez(split_path, train=train_indices, validation=validation_indices)
    split = np.load(split_path)
    combined = np.concatenate([split["train"], split["validation"]])
    if len(combined) != 60000 or not np.array_equal(np.sort(combined), np.arange(60000)):
        raise ValueError("Train/validation split is overlapping or incomplete")
    write_json(ROOT / "data" / "provenance.json", {
        "dataset": "Official Zalando Fashion-MNIST, 28x28 grayscale clothing images",
        "canonical_page": "https://github.com/zalandoresearch/fashion-mnist",
        "download_host": "Official zalandoresearch/fashion-mnist repository; official gzip MD5 checksums",
        "class_names": CLASS_NAMES,
        "files": manifest, "official_train_count": 60000, "official_test_count": 10000,
        "train_count": len(split["train"]), "validation_count": len(split["validation"]),
        "validation_per_class": 500, "split_seed": SEED, "split_sha256": digest(split_path),
        "test_policy": "Official 10000 test images are excluded from training, quantization calibration and checkpoint/model selection",
        "normalization": "Raw uint8 pixels; Poisson spike probability pixel/510; no crop, resizing, PCA or augmentation",
    })
    return train_images, train_labels, test_images, test_labels, split


def read_idx(raw, prefix):
    image_bytes = (raw / (prefix + "-images-idx3-ubyte")).read_bytes()
    label_bytes = (raw / (prefix + "-labels-idx1-ubyte")).read_bytes()
    image_magic, count, rows, columns = struct.unpack(">IIII", image_bytes[:16])
    label_magic, label_count = struct.unpack(">II", label_bytes[:8])
    if image_magic != 2051 or label_magic != 2049 or count != label_count:
        raise ValueError("Invalid official IDX headers")
    if len(image_bytes) != 16 + count * rows * columns or len(label_bytes) != 8 + count:
        raise ValueError("Invalid IDX lengths")
    images = np.frombuffer(image_bytes, dtype=np.uint8, offset=16).reshape(count, rows * columns).copy()
    labels = np.frombuffer(label_bytes, dtype=np.uint8, offset=8).astype(np.int64)
    if labels.min() != 0 or labels.max() != 9:
        raise ValueError("Invalid Fashion-MNIST labels")
    return images, labels


class Spike(torch.autograd.Function):
    @staticmethod
    def forward(context, voltage):
        context.save_for_backward(voltage)
        return (voltage >= 0).to(voltage.dtype)

    @staticmethod
    def backward(context, gradient):
        (voltage,) = context.saved_tensors
        return gradient / (1.0 + 5.0 * voltage.abs()).square()


def quantize_ste(value, scale, minimum, maximum):
    rounded = torch.clamp(torch.round(value * scale), minimum, maximum) / scale
    return value + (rounded - value).detach()


def floor_ste(value, scale):
    rounded = torch.floor(value * scale) / scale
    return value + (rounded - value).detach()


def encode(images, encoding, steps, generator=None):
    if encoding == "ttfs":
        phase = ((255 - images.to(torch.int64)) * (steps - 1)) // 255
        active = images > 12
        events = functional.one_hot(phase, num_classes=steps).permute(2, 0, 1)
        return (events & active.unsqueeze(0)).to(torch.float32)
    probabilities = images.to(torch.float32) / 510.0
    return (torch.rand((steps, *images.shape), generator=generator) < probabilities).to(torch.float32)


class MnistSNN(nn.Module):
    def __init__(self, encoding="ttfs", steps=16, hidden_scale=64, output_scale=128):
        super().__init__()
        self.encoding = encoding
        self.steps = steps
        self.hidden_scale = hidden_scale
        self.output_scale = output_scale
        self.quantized = False
        self.input_layer = nn.Linear(784, 48)
        self.output_layer = nn.Linear(48, 10)
        nn.init.normal_(self.input_layer.weight, std=0.06)
        nn.init.zeros_(self.input_layer.bias)
        nn.init.normal_(self.output_layer.weight, std=0.15)
        nn.init.zeros_(self.output_layer.bias)
        self.hidden_threshold = 0.5
        self.output_threshold = 4.0

    def forward(self, images, generator=None, return_activity=False, events_override=None):
        events = encode(images, self.encoding, self.steps, generator) if events_override is None else events_override
        input_weight, input_bias = self.input_layer.weight, self.input_layer.bias
        output_weight, output_bias = self.output_layer.weight, self.output_layer.bias
        if self.quantized:
            input_weight = quantize_ste(input_weight, self.hidden_scale, -127, 127)
            input_bias = quantize_ste(input_bias, self.hidden_scale, -4096, 4095)
            output_weight = quantize_ste(output_weight, self.output_scale, -127, 127)
            output_bias = quantize_ste(output_bias, self.output_scale, -32768, 32767)
        input_currents = functional.linear(events, input_weight, input_bias)
        hidden_state = images.new_zeros((images.shape[0], 48), dtype=torch.float32)
        output_state = images.new_zeros((images.shape[0], 10), dtype=torch.float32)
        logits = output_state.clone()
        hidden_count = images.new_zeros((), dtype=torch.float32)
        for step in range(self.steps):
            hidden_total = hidden_state + input_currents[step]
            hidden_spikes = Spike.apply(hidden_total - self.hidden_threshold)
            hidden_state = hidden_total - hidden_total / 8.0
            if self.quantized:
                hidden_state = hidden_total - floor_ste(hidden_total / 8.0, self.hidden_scale)
            hidden_state = torch.clamp_min(hidden_state, 0) * (1.0 - hidden_spikes.detach())
            output_total = output_state + functional.linear(hidden_spikes, output_weight, output_bias)
            logits = logits + output_total
            output_state = output_total - output_total / 16.0
            if self.quantized:
                output_state = output_total - floor_ste(output_total / 16.0, self.output_scale)
            output_state = torch.clamp_min(output_state, 0) * (output_total < self.output_threshold).detach()
            hidden_count = hidden_count + hidden_spikes.sum()
        if return_activity:
            return logits / self.steps, events.sum(), hidden_count
        return logits / self.steps

    def project_weights(self):
        with torch.no_grad():
            self.input_layer.weight.clamp_(-127 / self.hidden_scale, 127 / self.hidden_scale)
            self.output_layer.weight.clamp_(-127 / self.output_scale, 127 / self.output_scale)
            positive = self.input_layer.weight.clamp_min(0).sum(dim=1) * self.hidden_scale
            negative = (-self.input_layer.weight.clamp_max(0)).sum(dim=1) * self.hidden_scale
            maximum = torch.maximum(positive, negative)
            shrink = torch.clamp(3200.0 / torch.clamp_min(maximum, 1), max=1)
            self.input_layer.weight.mul_(shrink[:, None])


def load_model(checkpoint):
    saved = torch.load(checkpoint, map_location="cpu", weights_only=False)
    config = saved["config"]
    if config.get("dataset") != DATASET:
        raise ValueError("Checkpoint dataset identity is not Fashion-MNIST")
    model = MnistSNN(config["encoding"], config["steps"], config["hidden_scale"], config["output_scale"])
    model.load_state_dict(saved["model"])
    model.quantized = saved["quantized"]
    return model, saved


@torch.no_grad()
def evaluate(model, images, labels, batch_size=256, activity=False, seed=SEED + 100):
    model.eval()
    generator = torch.Generator().manual_seed(seed)
    correct, total_loss, input_count, hidden_count = 0, 0.0, 0.0, 0.0
    predictions = []
    started = time.perf_counter()
    for offset in range(0, len(labels), batch_size):
        batch_images = images[offset:offset + batch_size]
        batch_labels = labels[offset:offset + batch_size]
        if activity:
            logits, input_events, hidden_events = model(batch_images, generator, True)
            input_count += input_events.item()
            hidden_count += hidden_events.item()
        else:
            logits = model(batch_images, generator)
        predicted = logits.argmax(dim=1)
        correct += (predicted == batch_labels).sum().item()
        total_loss += functional.cross_entropy(logits, batch_labels, reduction="sum").item()
        predictions.extend(predicted.tolist())
    result = {"count": len(labels), "correct": correct, "accuracy": correct / len(labels),
              "loss": total_loss / len(labels), "cpu_seconds": time.perf_counter() - started,
              "encoding_seed": seed, "predictions": predictions}
    if activity:
        result.update(input_events_per_image=input_count / len(labels),
                      hidden_events_per_image=hidden_count / len(labels),
                      input_event_density=input_count / (len(labels) * 784 * model.steps))
    return result


def train(args):
    seed_all(args.seed, args.threads)
    train_images, train_labels, _, _, split = prepare_data()
    images = torch.from_numpy(train_images)
    labels = torch.from_numpy(train_labels)
    training_images, training_labels = images[split["train"]], labels[split["train"]]
    validation_images, validation_labels = images[split["validation"]], labels[split["validation"]]
    run_name = f"{args.encoding}_t{args.steps}_h48_seed{args.seed}"
    run = ROOT / "results" / run_name
    run.mkdir(parents=True, exist_ok=True)
    if (run / "history.jsonl").exists():
        raise FileExistsError(f"Training history already exists: {run}. Choose a new --seed for another run.")
    config = vars(args).copy()
    config.update(dataset=DATASET, class_names=CLASS_NAMES, input_features=784, hidden_neurons=48, classes=10, hidden_scale=64,
                  output_scale=128, train_count=55000, validation_count=5000,
                  test_used_for_selection=False, split_sha256=digest(ROOT / "data" / "split_seed20261102.npz"))
    write_json(run / "config.json", config)
    model = MnistSNN(args.encoding, args.steps)
    if args.warm_start:
        previous, _ = load_model(args.warm_start)
        model.load_state_dict(previous.state_dict())
    optimizer = torch.optim.Adam(model.parameters(), lr=args.learning_rate)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, args.epochs, eta_min=args.learning_rate / 15)
    best_float, best_quantized = (-1.0, math.inf), (-1.0, math.inf)
    start = time.perf_counter()
    history = []
    generator = torch.Generator().manual_seed(args.seed + 1)
    for epoch in range(1, args.epochs + 1):
        epoch_start = time.perf_counter()
        model.train()
        model.quantized = epoch > args.epochs - args.qat_epochs
        permutation = torch.randperm(len(training_labels), generator=generator)
        correct, loss_sum = 0, 0.0
        for offset in range(0, len(permutation), args.batch_size):
            indices = permutation[offset:offset + args.batch_size]
            batch_images, batch_labels = training_images[indices], training_labels[indices]
            optimizer.zero_grad(set_to_none=True)
            logits = model(batch_images, generator)
            loss = functional.cross_entropy(logits, batch_labels)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 5.0)
            optimizer.step()
            model.project_weights()
            loss_sum += loss.item() * len(indices)
            correct += (logits.argmax(1) == batch_labels).sum().item()
        validation = evaluate(model, validation_images, validation_labels, args.batch_size)
        validation.pop("predictions")
        row = {"epoch": epoch, "quantized": model.quantized,
               "train_loss": loss_sum / len(training_labels), "train_accuracy": correct / len(training_labels),
               "validation": validation, "learning_rate": optimizer.param_groups[0]["lr"],
               "epoch_seconds": time.perf_counter() - epoch_start, "elapsed_seconds": time.perf_counter() - start}
        history.append(row)
        with (run / "history.jsonl").open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(row) + "\n")
        score = (validation["accuracy"], -validation["loss"])
        previous_score = best_quantized if model.quantized else best_float
        if score > previous_score:
            checkpoint = {"model": model.state_dict(), "config": config, "epoch": epoch,
                          "quantized": model.quantized, "validation": validation}
            torch.save(checkpoint, run / ("best_int8.pt" if model.quantized else "best_float.pt"))
            if model.quantized:
                best_quantized = score
            else:
                best_float = score
        scheduler.step()
        print(f"{run_name} ep={epoch:02d}/{args.epochs} qat={model.quantized} "
              f"train={correct / len(training_labels):.4%} val={validation['accuracy']:.4%} "
              f"seconds={row['epoch_seconds']:.1f}", flush=True)
        write_json(run / "training_summary.json", {"config": config, "completed_epochs": epoch,
                   "best_float_validation_accuracy": best_float[0],
                   "best_int8_validation_accuracy": best_quantized[0],
                   "elapsed_seconds": time.perf_counter() - start, "history": history})
    return run


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--download-only", action="store_true")
    parser.add_argument("--encoding", choices=["ttfs", "poisson"], default="poisson")
    parser.add_argument("--steps", type=int, default=32)
    parser.add_argument("--epochs", type=int, default=40)
    parser.add_argument("--qat-epochs", type=int, default=15)
    parser.add_argument("--batch-size", type=int, default=256)
    parser.add_argument("--learning-rate", type=float, default=0.003)
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--seed", type=int, default=SEED)
    parser.add_argument("--warm-start")
    arguments = parser.parse_args()
    if arguments.download_only:
        prepare_data()
    else:
        train(arguments)
