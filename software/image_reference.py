"""Original hardware-matched image encoding and integer inference functions."""
import numpy as np

CONSTANTS = np.array([0x9E3779B9, 0x243F6A88, 0xB7E15162], dtype=np.uint32)


def xorshift(values):
    values = values ^ (values << np.uint32(13))
    values = values ^ (values >> np.uint32(17))
    return values ^ (values << np.uint32(5))


def hardware_events(images, seeds, steps=32):
    images = np.asarray(images, dtype=np.uint8)
    seeds = np.asarray(seeds, dtype=np.uint32)
    states = seeds[None, :] ^ CONSTANTS[:, None]
    states = np.where(states == 0, np.arange(1, 4, dtype=np.uint32)[:, None], states)
    events = np.zeros((steps, len(images), 784), dtype=np.uint8)
    rejected = np.zeros(len(images), dtype=np.int64)
    for base in range(0, steps, 3):
        active = min(3, steps - base)
        for pixel in range(784):
            pending = np.arange(len(images))
            while len(pending):
                states[:, pending] = xorshift(states[:, pending])
                draws = states[:, pending] >> np.uint32(23)
                accepted = np.all(draws[:active] < 510, axis=0)
                indices = pending[accepted]
                events[base:base + active, indices, pixel] = draws[:active, accepted] < images[indices, pixel]
                rejected[pending[~accepted]] += 1
                pending = pending[~accepted]
    return events, rejected

def integer_reference(events, parameters):
    events = np.asarray(events, dtype=np.int64)
    steps, batch, _ = events.shape
    hidden_state = np.zeros((batch, 48), dtype=np.int64)
    output_state = np.zeros((batch, 10), dtype=np.int64)
    scores = np.zeros((batch, 10), dtype=np.int64)
    hidden_spikes, output_totals, hidden_currents = [], [], []
    for step in range(steps):
        current = events[step] @ parameters["input_weight"].T + parameters["input_bias"]
        total = hidden_state + current
        spikes = total >= parameters["input_threshold"]
        hidden_state = np.where(spikes | (total < 0), 0, total - (total >> 3))
        output_total = output_state + spikes.astype(np.int64) @ parameters["output_weight"].T + parameters["output_bias"]
        scores += output_total
        output_state = np.where((output_total < 0) | (output_total >= parameters["output_threshold"]),
                                0, output_total - (output_total >> 4))
        hidden_currents.append(current)
        hidden_spikes.append(spikes)
        output_totals.append(output_total)
    return scores, np.array(hidden_spikes), np.array(output_totals), np.array(hidden_currents)
