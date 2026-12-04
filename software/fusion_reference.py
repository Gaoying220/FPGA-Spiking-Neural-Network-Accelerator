"""Original fusion encoding, raw-data parsing and integer recurrence, extracted for portability."""
from pathlib import Path
import hashlib
import numpy as np
import torch

REGIONS: tuple[tuple[int, ...], ...] = (
    (0, 1, 2, 3, 5, 6, 7, 8, 14, 15, 16),
    (4, 9, 10, 11, 12, 13, 17, 18, 19, 20, 21, 25, 26, 27),
    (22, 23, 24, 30, 34, 35, 41, 42, 43, 44, 48, 49, 50, 51),
    (28, 29, 31, 32, 33, 36, 37, 38, 39, 40, 45, 46, 47),
)


def latency_thresholds_q8(median: np.ndarray, scale: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    levels = np.asarray([0.5, 1.5, 2.5], dtype=np.float64) / 3.0
    positive_raw = median[:, None] + scale[:, None] * levels
    negative_raw = median[:, None] - scale[:, None] * levels
    positive = np.rint(positive_raw * 256).astype(np.int64)
    negative = np.rint(negative_raw * 256).astype(np.int64)
    for feature in range(14, len(median)):
        for level in (0, 2):
            if abs(positive_raw[feature, level] - round(positive_raw[feature, level])) < 1e-7:
                positive[feature, level] += 1
            if abs(negative_raw[feature, level] - round(negative_raw[feature, level])) < 1e-7:
                negative[feature, level] -= 1
    return positive, negative

def statistics_codes(raw, median, scale):
    raw = raw.astype(np.int64)
    axes = raw[:, :, :3]
    taxels = np.abs(raw[:, :, 3:].reshape(-1, 64, 52, 3))
    normal = np.abs(axes[:, :, 2])
    tangent = np.abs(axes[:, :, :2]).sum(axis=2)
    magnitude = np.abs(axes).sum(axis=2)
    array_normal = taxels[:, :, :, 2].sum(axis=2)
    array_tangent = taxels[:, :, :, :2].sum(axis=(2, 3))
    previous_normal = np.concatenate((normal[:, :1], normal[:, :-1]), axis=1)
    previous_tangent = np.concatenate((tangent[:, :1], tangent[:, :-1]), axis=1)
    previous_magnitude = np.concatenate((magnitude[:, :1], magnitude[:, :-1]), axis=1)
    specs = [
        (tangent << 8, normal + 1), (array_tangent << 8, array_normal + 1),
        (axes[:, :, 0] << 8, magnitude + 1), (axes[:, :, 1] << 8, magnitude + 1),
        (axes[:, :, 2] << 8, magnitude + 1), (tangent << 8, magnitude + 1),
        (np.abs(normal - previous_normal) << 8, normal + 1),
        (np.abs(tangent - previous_tangent) << 8, tangent + 1),
        (np.abs(magnitude - previous_magnitude) << 8, magnitude + 1),
        (np.abs(tangent * (previous_normal + 1) - previous_tangent * (normal + 1)) << 8,
         (normal + 1) * (previous_normal + 1)),
        (array_normal << 8, normal + 1), (array_tangent << 8, tangent + 1),
        (array_normal << 8, magnitude + 1), ((magnitude > 1).astype(np.int64) << 8, 1),
        (normal << 8, 1), (tangent << 8, 1), (magnitude << 8, 1), (array_normal << 8, 1),
    ]
    for region in REGIONS:
        selected = taxels[:, :, list(region)]
        specs.extend(((selected[:, :, :, 2].sum(axis=2) << 8, 1),
                      (selected[:, :, :, :2].sum(axis=(2, 3)) << 8, 1)))
    positive, negative = latency_thresholds_q8(median, scale)
    codes = np.zeros((*raw.shape[:2], 26), dtype=np.uint8)
    for feature, (lhs, denominator) in enumerate(specs):
        denominator = np.broadcast_to(denominator, lhs.shape).copy()
        if 6 <= feature <= 9:
            denominator[:, 0] = 1
        for polarity, thresholds in ((0, positive), (1, negative)):
            if feature == 9 and polarity:
                allowed = np.zeros(lhs.shape, dtype=bool)
                allowed[:, 0] = True
            else:
                allowed = np.ones(lhs.shape, dtype=bool)
            for level in (3, 2, 1):
                rhs = int(thresholds[feature, level - 1]) * denominator
                match = lhs >= rhs if not polarity else lhs <= rhs
                selected = allowed & (codes[:, :, feature] == 0) & match
                codes[:, :, feature][selected] = 8 + polarity * 4 + 3 - level
    return codes

@torch.jit.script
def integer_sequence(currents: torch.Tensor, output_weight: torch.Tensor,
                     output_bias: torch.Tensor, hidden_threshold: torch.Tensor, output_threshold: int):
    hidden_membrane = torch.zeros((currents.size(0), 48), dtype=torch.int64)
    output_membrane = torch.zeros((currents.size(0), 5), dtype=torch.int64)
    logits = torch.zeros_like(output_membrane)
    for tick in range(256):
        total = currents[:, tick, :] + hidden_membrane
        spikes = (total >= hidden_threshold).to(torch.int64)
        hidden_membrane = torch.where((total < 0) | (total >= hidden_threshold), 0, total - (total >> 3))
        output_total = spikes @ output_weight.t() + output_bias + output_membrane
        output_membrane = torch.where((output_total < 0) | (output_total >= output_threshold), 0,
                                      output_total - (output_total >> 4))
        logits += output_total
    return logits


def evaluate_codes(codes, parameters):
    results = []
    for start in range(0, len(codes), 128):
        batch = torch.from_numpy(codes[start:start + 128].astype(np.int64))
        expanded = batch.unsqueeze(2)
        active = ((expanded & 8) != 0) & ((expanded & 3) == torch.arange(4).view(1, 1, 4, 1))
        events = torch.cat((active & ((expanded & 4) == 0), active & ((expanded & 4) != 0)), dim=3)
        currents_float = (events.reshape(-1, 256, 72).float()
                          @ torch.tensor(parameters["hidden_weight"].T, dtype=torch.float32)
                          + torch.tensor(parameters["hidden_bias"], dtype=torch.float32))
        if not torch.equal(currents_float, currents_float.round()):
            raise AssertionError("input projection lost integer precision")
        results.append(integer_sequence(currents_float.long(), torch.from_numpy(parameters["output_weight"]),
                                       torch.from_numpy(parameters["output_bias"]),
                                       torch.from_numpy(parameters["hidden_threshold"]),
                                       int(parameters["output_threshold"][0])).numpy())
        if start % 1024 == 0:
            print(f"INTEGER_VALIDATION {start}/{len(codes)}", flush=True)
    return np.concatenate(results)

def digest(path: Path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def timestamp(value: str):
    h, m, s = value.split(":")
    return (int(h) * 3600 + int(m) * 60 + float(s)) * 1000


def read_capture(path: Path):
    with path.open(encoding="utf-8-sig") as f:
        header = f.readline().strip().split(",")
    expected = ["Timestamp", *[f"0-2-1x1-{a}" for a in "XYZ"],
                *[f"0-2-NxN-{a}[{i}]" for i in range(52) for a in "XYZ"]]
    if header != expected:
        raise ValueError(f"unexpected CSV columns: {path}")
    times = np.genfromtxt(path, delimiter=",", skip_header=1, usecols=0, dtype=str)
    data = np.loadtxt(path, delimiter=",", skiprows=1, usecols=range(1, 160), dtype=np.float32)
    ts = np.maximum.accumulate(np.array([timestamp(t) for t in times], dtype=np.float64))
    finite = np.isfinite(data).all(axis=1) & np.isfinite(ts)
    data, ts = data[finite], ts[finite]
    target = np.arange(ts[0], ts[-1] + 1e-6, 23.0)
    indices = np.searchsorted(ts, target, side="right") - 1
    frames = data[indices]
    stats = {"resampled_frames": len(frames), "window_count": (len(frames) - 64) // 8 + 1,
             "source_duration_ms": float(target[-1] - target[0]), "effective_interval_ms": 23.0,
             "source_sha256": digest(path)}
    return frames, stats
