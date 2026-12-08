"""Synthesize skating, idle, pirouette and winter ambience sounds for Aurora Lake.

Run from the project root:
    uv run --with numpy --with scipy --with soundfile --with matplotlib python audio/make_sounds.py

Writes 44.1 kHz WAVs to audio/sfx and audio/ambient, a labelled sound board for auditioning in
Audacity, a manifest, and a spectrogram sheet in audio/review.

Idle, spin and pirouette sounds are laid out on the same timeline as their animation (frames at
30 fps, matching blender/idle_fidgets.py and blender/pirouette.py), so starting the sound when the
animation starts keeps every tap and whoosh in sync. Loops crossfade (or are built periodic) so
they repeat without a seam.
"""

import json
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal
from scipy.interpolate import PchipInterpolator

SR = 44100
FPS = 30
ROOT = Path(__file__).parent


# ----------------------------------------------------------------------------------------------
# Building blocks


def n(seconds):
    return int(round(seconds * SR))


def time(seconds):
    return np.arange(n(seconds)) / SR


def frame(f):
    return f / FPS


def noise(seconds, seed):
    return np.random.default_rng(seed).standard_normal(n(seconds))


def unit(x):
    peak = np.max(np.abs(x))
    return x / peak if peak > 0 else x


def peak_db(x, db):
    return unit(x) * 10 ** (db / 20)


def rms_db(x, db):
    y = x * (10 ** (db / 20) / np.sqrt(np.mean(x**2)))
    peak = np.max(np.abs(y))
    return np.tanh(y / peak * 1.2) / np.tanh(1.2) * min(peak, 0.95) if peak > 0.95 else y


def envelope(seconds, points, power=1.0):
    times, values = zip(*points)
    return np.interp(time(seconds), times, values) ** power


def wander(seconds, rate_hz, seed, lo=0.0, hi=1.0):
    """Smooth random curve that changes direction roughly rate_hz times per second."""
    count = max(4, int(seconds * rate_hz) + 3)
    knots = np.linspace(0.0, seconds, count)
    values = np.random.default_rng(seed).uniform(lo, hi, count)
    return PchipInterpolator(knots, values)(time(seconds))


def log_band(freqs, centre, octaves):
    """Gaussian band-pass in log frequency, `octaves` wide (one standard deviation)."""
    return np.exp(-0.5 * (np.log2(np.maximum(freqs, 1.0) / centre) / octaves) ** 2)


def shape(x, gain_fn, nperseg=2048):
    """Filter x with a time-varying magnitude response gain_fn(times[1, T], freqs[F, 1])."""
    noverlap = nperseg * 3 // 4
    freqs, times, spec = signal.stft(x, SR, nperseg=nperseg, noverlap=noverlap)
    _, y = signal.istft(spec * gain_fn(times[None, :], freqs[:, None]), SR, nperseg=nperseg, noverlap=noverlap)
    return np.pad(y, (0, max(0, len(x) - len(y))))[: len(x)]


def shaped_noise(seconds, gain_fn, seed, nperseg=2048):
    return shape(noise(seconds, seed), gain_fn, nperseg)


def butter(x, kind, cutoff, order=4):
    return signal.sosfilt(signal.butter(order, cutoff, kind, fs=SR, output="sos"), x)


def brown(seconds, seed):
    return butter(np.cumsum(noise(seconds, seed)), "highpass", 20, order=2)


def modes(seconds, freqs, decays, amps):
    t = time(seconds)
    return sum(a * np.sin(2 * np.pi * f * t) * np.exp(-t / d) for f, d, a in zip(freqs, decays, amps))


def reverb(x, seconds, seed, damping=5000.0, mix=0.3):
    """Convolution reverb with a synthetic exponentially decaying tail; output includes the tail."""
    ir = butter(noise(seconds, seed) * np.exp(-6.9 * time(seconds) / seconds), "lowpass", damping, order=2)
    ir /= np.sqrt(np.sum(ir**2))
    dry = np.pad(x, (0, len(ir)))
    wet = signal.fftconvolve(dry, ir)[: len(dry)]
    return (1 - mix) * dry + mix * unit(wet) * np.max(np.abs(x))


def seamless(x, loop_seconds, fade_seconds):
    """Crossfade the audio past loop_seconds back over the start so the result loops cleanly."""
    length, fade = n(loop_seconds), n(fade_seconds)
    y = x[..., :length].copy()
    w = np.linspace(0.0, np.pi / 2, fade)
    y[..., :fade] = x[..., :fade] * np.sin(w) + x[..., length : length + fade] * np.cos(w)
    return y


class Timeline:
    def __init__(self, seconds):
        self.buf = np.zeros(n(seconds))

    def add(self, at, sound, gain=1.0):
        start = n(at)
        end = min(len(self.buf), start + len(sound))
        self.buf[start:end] += gain * sound[: end - start]


# ----------------------------------------------------------------------------------------------
# Skating and body sounds


def blade_hiss(seconds, seed, brightness=1.0):
    """Steel on ice: a bright band of noise with fast chatter and a faint low body."""

    def gain(t, f):
        bands = (
            log_band(f, 3800 * brightness, 0.6)
            + 0.15 * log_band(f, 8500 * brightness, 0.5)
            + 0.15 * log_band(f, 300, 0.7)
        )
        return bands * (np.maximum(f, 100) / 3800) ** -0.5

    x = shaped_noise(seconds, gain, seed)
    return x * wander(seconds, 22, seed + 1, 0.65, 1.0) * wander(seconds, 0.7, seed + 2, 0.8, 1.0)


def push_carve(seed, pitch=1.0, length=0.5):
    """A blade digging in and pushing off: rising scrape with icy grit and a soft plant."""
    rng = np.random.default_rng(seed)

    def gain(t, f):
        centre = np.exp(np.interp(t, [0, length * 0.2, length], np.log([2200 * pitch, 3200 * pitch, 4800 * pitch])))
        bands = log_band(f, centre, 0.5) + 0.2 * log_band(f, 7500 * pitch, 0.5)
        return bands * (np.maximum(f, 100) / 3000) ** -0.5

    scrape = shaped_noise(length, gain, seed, nperseg=512)
    impulses = (rng.random(n(length)) < 0.004) * rng.uniform(0.3, 1.0, n(length))
    grain = rng.standard_normal(n(0.002)) * np.exp(-time(0.002) / 0.0006)
    grit = butter(signal.fftconvolve(impulses, grain)[: n(length)], "highpass", 2500)
    env = envelope(length, [(0, 0), (0.03, 1.0), (0.14, 0.8), (length, 0)], power=1.5)
    t = time(length)
    plant = np.sin(2 * np.pi * 85 * t) * np.exp(-t / 0.05)
    return unit(scrape) * env + 0.5 * unit(grit) * env + 0.3 * plant


def toe_tap(seed, pitch=1.0):
    """Toe pick striking ice: a sharp click, a short icy ring and a small knock."""
    t = time(0.3)
    click = butter(noise(0.3, seed), "highpass", 2000) * np.exp(-t / 0.0015)
    ring = modes(0.3, [2150 * pitch, 3380 * pitch, 5260 * pitch, 7100 * pitch], [0.05, 0.035, 0.025, 0.015],
                 [0.5, 0.35, 0.25, 0.15])
    knock = np.sin(2 * np.pi * 180 * t) * np.exp(-t / 0.025)
    return 0.8 * unit(click) + 0.6 * unit(ring) + 0.35 * knock


def swish(seed, length, low, high, width=0.8):
    """A quick movement of air or fabric, its band sweeping from low to high."""

    def gain(t, f):
        return log_band(f, np.exp(np.interp(t, [0, length], np.log([low, high]))), width)

    return shaped_noise(length, gain, seed, nperseg=512) * envelope(length, [(0, 0), (length * 0.3, 1), (length, 0)], 1.2)


def rustle(seed, length):
    """Winter clothing shifting."""

    def gain(t, f):
        return log_band(f, 1800, 0.9)

    x = shaped_noise(length, gain, seed, nperseg=1024)
    env = envelope(length, [(0, 0), (0.08, 1), (length * 0.6, 0.7), (length, 0)])
    return x * wander(length, 14, seed + 1, 0.15, 1.0) ** 2 * env


def blow(seed, length=0.75):
    """A warm breath into cupped hands."""

    def gain(t, f):
        formants = log_band(f, 480, 0.5) + 0.7 * log_band(f, 1150, 0.4) + 0.35 * log_band(f, 2500, 0.5)
        return formants / (1 + (f / 4000) ** 4)

    x = shaped_noise(length, gain, seed)
    env = envelope(length, [(0, 0), (0.12, 1), (0.4, 0.85), (length, 0)])
    return x * env * wander(length, 9, seed + 1, 0.85, 1.0)


def rub(seed, centre):
    """One stroke of palms rubbing together."""
    length = 0.14

    def gain(t, f):
        return log_band(f, centre, 0.9)

    return shaped_noise(length, gain, seed, nperseg=512) * np.sin(np.pi * time(length) / length) ** 2


def chatter(seed, length=0.65):
    """Teeth chattering from the cold."""
    rng = np.random.default_rng(seed)
    line = Timeline(length)
    at = 0.02
    while at < length - 0.03:
        line.add(at, modes(0.02, [2800 * rng.uniform(0.95, 1.05), 4100], [0.004, 0.003], [1.0, 0.6]), rng.uniform(0.5, 1.0))
        at += rng.uniform(0.06, 0.09)
    return line.buf * envelope(length, [(0, 0.6), (0.2, 1), (length, 0.3)])


def landing(seed):
    """Landing a hop: a low thump, a burst of snow and a short carve."""
    t = time(0.45)
    freq = 50 + 60 * np.exp(-t / 0.08)
    thump = np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-t / 0.11)
    burst = butter(noise(0.45, seed), "lowpass", 700) * np.exp(-t / 0.05)
    line = Timeline(0.45)
    line.add(0.015, push_carve(seed + 5, pitch=0.9, length=0.35), 0.6)
    return 0.8 * unit(thump) + 0.4 * unit(burst) + line.buf


def spin_whoosh(seed, length, revs_per_second):
    """Air rushing past a spinning body, swelling once per revolution, over a blade hiss."""
    t = time(length)
    times, rates = zip(*revs_per_second)
    swing = (0.5 + 0.5 * np.cos(2 * np.pi * np.cumsum(np.interp(t, times, rates)) / SR)) ** 2

    def gain(tt, f):
        return log_band(f, 700 + 900 * np.interp(tt, t, swing), 0.7)

    air = shaped_noise(length, gain, seed) * (0.35 + 0.65 * swing)
    env = envelope(length, [(0, 0), (0.08, 1), (length - 0.15, 1), (length, 0)])
    return (unit(air) + 0.45 * unit(blade_hiss(length, seed + 7, brightness=1.1))) * env


def bell(freq, length, seed=0):
    """A small glassy bell."""
    t = time(length)
    rng = np.random.default_rng(seed)
    partials = ((1.0, 1.0, 1.0), (2.0, 0.45, 0.6), (2.76, 0.3, 0.45), (4.07, 0.18, 0.3), (5.4, 0.1, 0.22))
    tone = sum(a * np.sin(2 * np.pi * freq * r * t + rng.uniform(0, 2 * np.pi)) * np.exp(-t / (0.5 * d))
               for r, a, d in partials)
    return tone * (1 - np.exp(-t / 0.002))


def sparkle(notes, spacing, seed, gain=1.0):
    """Quick rising run of bells with a frosty shimmer, for joyful moments."""
    line = Timeline(1.6)
    for i, freq in enumerate(notes):
        line.add(i * spacing, bell(freq, 1.2, seed + i), 0.8 ** i)
    t = time(1.6)
    frost = butter(noise(1.6, seed + 50), "highpass", 7000) * np.exp(-t / 0.25) * 0.08
    return reverb(unit(line.buf + frost), 0.9, seed + 60, damping=7000, mix=0.35) * gain


# ----------------------------------------------------------------------------------------------
# Animation-synced one-shots (timelines follow the Blender key frames)


def idle_blade_check():
    line = Timeline(frame(100) + 0.6)
    line.add(frame(10), rustle(201, 0.4), 0.35)
    line.add(frame(18), rustle(202, 0.35), 0.4)
    line.add(frame(30), swish(203, 0.22, 2400, 4600), 0.7)
    line.add(frame(47), swish(204, 0.22, 2600, 4800), 0.65)
    line.add(frame(68), toe_tap(205), 1.0)
    line.add(frame(80), toe_tap(206, pitch=1.04), 0.9)
    line.add(frame(86), rustle(207, 0.3), 0.3)
    return line.buf


def idle_warm_hands():
    line = Timeline(frame(110) + 0.6)
    line.add(frame(8), rustle(211, 0.4), 0.35)
    for i, f in enumerate(range(15, 48, 5)):
        line.add(frame(f), rub(212 + i, 2000 if i % 2 else 2600), 0.55)
    line.add(frame(56), blow(220), 0.8)
    line.add(frame(69), chatter(221), 0.4)
    line.add(frame(69), rustle(222, 0.5), 0.25)
    line.add(frame(92), rustle(223, 0.4), 0.3)
    return line.buf


def idle_spin():
    line = Timeline(frame(104) + 1.4)
    line.add(frame(6), swish(231, 0.3, 700, 1800), 0.35)
    line.add(frame(18), push_carve(232, pitch=1.05), 0.9)
    whoosh = spin_whoosh(233, frame(56), [(0, 0.9), (0.27, 1.25), (1.47, 1.25), (1.73, 0.6), (1.87, 0.2)])
    line.add(frame(20), whoosh, 0.8)
    line.add(frame(72), push_carve(234, pitch=1.25, length=0.4), 0.6)
    line.add(frame(80), toe_tap(235, pitch=0.97), 0.6)
    line.add(frame(80), sparkle([1568.0, 2093.0], 0.07, 236), 0.25)
    return line.buf


def pirouette():
    line = Timeline(frame(80) + 1.6)
    line.add(0.0, sparkle([1046.5, 1318.5, 1568.0, 2093.0], 0.06, 241), 0.8)
    line.add(frame(6), rustle(242, 0.3), 0.3)
    line.add(frame(12), swish(243, 0.2, 600, 1600), 0.5)
    line.add(frame(19), landing(244), 0.8)
    whoosh = spin_whoosh(245, frame(43), [(0, 1.6), (0.15, 2.0), (1.17, 2.0), (1.37, 1.2), (1.43, 0.4)])
    line.add(frame(20), whoosh, 0.85)
    line.add(frame(61), push_carve(246, pitch=1.2, length=0.4), 0.6)
    line.add(frame(66), sparkle([1568.0, 2093.0, 2637.0], 0.05, 247), 0.5)
    return line.buf


# ----------------------------------------------------------------------------------------------
# Winter ambience


def wind_loop(loop_seconds=60.0, fade=4.0, seed=100):
    """Soft gusty wind across open ice, with a faint whistle when it picks up. Stereo."""
    total = loop_seconds + fade
    t = time(total)
    shared = wander(total, 0.07, seed, 0, 1)
    channels = []
    for ch in range(2):
        gust = (0.75 * shared + 0.25 * wander(total, 0.1, seed + 10 + ch, 0, 1)) ** 1.4
        pitch = wander(total, 0.05, seed + 40 + ch, -1, 1)

        def body(tt, f, gust=gust):
            cutoff = 220 + 1000 * np.interp(tt, t, gust)
            return (np.maximum(f, 30) / 100) ** -0.7 / (1 + (f / cutoff) ** 4) * (1 - np.exp(-f / 40))

        def whistle(tt, f, gust=gust, pitch=pitch):
            centre = 650 * (1 + 0.2 * np.interp(tt, t, pitch))
            return log_band(f, centre, 0.06) * np.interp(tt, t, gust) ** 2

        base = shaped_noise(total, body, seed + 20 + ch, nperseg=4096)
        tone = shaped_noise(total, whistle, seed + 30 + ch, nperseg=8192)
        channels.append(unit(base) * (0.3 + 0.7 * gust) + 0.12 * unit(tone))
    return seamless(np.stack(channels), loop_seconds, fade)


def ice_sing(seed):
    """The eerie descending 'pew' of lake ice shifting far away, echoing across the surface."""
    rng = np.random.default_rng(seed)
    line = Timeline(4.0)
    at = 0.2
    for _ in range(rng.integers(3, 6)):
        f_hi, f_lo, length = rng.uniform(2200, 4200), rng.uniform(180, 450), rng.uniform(0.18, 0.5)
        t = time(length)
        ratio = f_lo / f_hi
        phase = 2 * np.pi * f_hi * length / np.log(ratio) * (ratio ** (t / length) - 1)
        tone = (np.sin(phase) + 0.25 * np.sin(2 * phase)) * np.exp(-t / (length * 0.6)) * (1 - np.exp(-t / 0.003))
        line.add(at, tone, rng.uniform(0.5, 1.0))
        at += rng.uniform(0.08, 0.7)
    return butter(reverb(line.buf, 3.5, seed + 1, damping=3000, mix=0.65), "lowpass", 5000)


def ice_boom(seed):
    """A deep distant boom as the lake ice settles."""
    t = time(4.0)
    freq = 30 + 25 * np.exp(-t / 0.3)
    thump = np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-t / 0.9)
    rumble = butter(brown(4.0, seed), "lowpass", 180) * np.exp(-t / 1.6)
    crack = butter(noise(4.0, seed + 1), "bandpass", [800, 3000]) * np.exp(-t / 0.02)
    x = 0.9 * unit(thump) + 0.6 * unit(rumble) + 0.3 * unit(crack)
    return reverb(x, 4.0, seed + 2, damping=1500, mix=0.5)


def aurora_loop(seconds=30.0, seed=300):
    """A faint, slowly breathing pad with frost sparkles for the aurora overhead. Stereo.

    Built exactly periodic (pad frequencies on a 1/seconds grid, sparkles and reverb wrapped
    circularly) so it loops without any crossfade.
    """
    length = n(seconds)
    t = np.arange(length) / SR
    rng = np.random.default_rng(seed)

    def on_grid(freq):
        return round(freq * seconds) / seconds

    def periodic_wander(cycles=4):
        curve = sum(rng.uniform(0.3, 1.0) / k * np.sin(2 * np.pi * k * t / seconds + rng.uniform(0, 2 * np.pi))
                    for k in range(1, cycles + 1))
        return (curve - curve.min()) / (curve.max() - curve.min())

    out = np.zeros((2, length))
    for i, root in enumerate((146.83, 220.0, 349.23, 523.25, 659.26)):  # D minor 9, spread wide
        tone = sum(np.sin(2 * np.pi * on_grid(root * 2 ** (cents / 1200)) * t + rng.uniform(0, 2 * np.pi))
                   for cents in (-4, 0, 4)) / 3
        voice = tone * (0.4 + 0.6 * periodic_wander()) * 0.9**i
        pan = 0.15 + 0.7 * periodic_wander(2)
        out[0] += voice * np.cos(pan * np.pi / 2)
        out[1] += voice * np.sin(pan * np.pi / 2)
    spectrum = np.fft.rfftfreq(length, 1 / SR)
    out = np.fft.irfft(np.fft.rfft(out, axis=1) / (1 + (spectrum / 2500) ** 2), n=length, axis=1)

    sparkles = np.zeros((2, length))
    notes = (1174.7, 1318.5, 1568.0, 1760.0, 2093.0, 2349.3, 2637.0, 3136.0)
    for k in range(22):
        ping = bell(rng.choice(notes), 1.5, seed + k) * rng.uniform(0.3, 1.0)
        start, pan = rng.integers(0, length), rng.uniform(0.1, 0.9)
        idx = (start + np.arange(len(ping))) % length
        np.add.at(sparkles[0], idx, ping * np.cos(pan * np.pi / 2))
        np.add.at(sparkles[1], idx, ping * np.sin(pan * np.pi / 2))
    ir = np.zeros(length)
    tail = butter(noise(3.0, seed + 99) * np.exp(-6.9 * time(3.0) / 3.0), "lowpass", 6000, order=2)
    ir[: len(tail)] = tail / np.sqrt(np.sum(tail**2))
    wet = np.fft.irfft(np.fft.rfft(sparkles, axis=1) * np.fft.rfft(ir), n=length, axis=1)
    return unit(out) + 0.18 * unit(0.4 * sparkles + wet)


# ----------------------------------------------------------------------------------------------
# Output


def save(path, x):
    path.parent.mkdir(parents=True, exist_ok=True)
    sf.write(path, (x.T if x.ndim == 2 else x).astype(np.float32), SR, subtype="PCM_16")


def build():
    sounds = {}  # name -> (folder, audio, metadata)

    def add(name, folder, audio, **meta):
        sounds[name] = (folder, audio, meta)

    add("glide_loop", "sfx", rms_db(seamless(blade_hiss(4.5, 11), 4.0, 0.5), -20), loop=True,
        use="Continuous while skating; scale volume and pitch with speed")
    for i, pitch in enumerate((1.0, 0.94, 1.07), start=1):
        add(f"push_carve_{i}", "sfx", peak_db(push_carve(20 + i, pitch=pitch), -1), loop=False,
            use="One per push; pick a random variant, vary pitch/volume per style")
    add("toe_tap", "sfx", peak_db(toe_tap(30), -1), loop=False, use="General toe pick tap")
    add("idle_blade_check", "sfx", peak_db(idle_blade_check(), -1), loop=False, syncs_with="IdleBladeCheck",
        use="Start together with the IdleBladeCheck animation")
    add("idle_warm_hands", "sfx", peak_db(idle_warm_hands(), -1), loop=False, syncs_with="IdleWarmHands",
        use="Start together with the IdleWarmHands animation")
    add("idle_spin", "sfx", peak_db(idle_spin(), -1), loop=False, syncs_with="IdleSpin",
        use="Start together with the IdleSpin animation")
    add("pirouette", "sfx", peak_db(pirouette(), -1), loop=False, syncs_with="ContactPirouette",
        use="Start together with the ContactPirouette animation (the chime marks the bump)")
    add("ambient_wind_loop", "ambient", rms_db(wind_loop(), -24), loop=True,
        use="Swells in and out at varying volumes, taking turns with the aurora shimmer; stereo")
    add("ambient_aurora_loop", "ambient", rms_db(aurora_loop(), -30), loop=True,
        use="Swells in and out at varying volumes, taking turns with the wind; very quiet")
    for i in range(1, 4):
        add(f"ambient_ice_sing_{i}", "ambient", peak_db(ice_sing(400 + i), -6), loop=False,
            use="Plays with a shooting star, one of the three picked at random by the server so everyone hears "
                "the same")
    for i in range(1, 3):
        add(f"ambient_ice_boom_{i}", "ambient", peak_db(ice_boom(500 + i), -4), loop=False,
            use="From the direction of a relic station or another skater as it comes into view, at most every 3 "
                "minutes")

    manifest = {}
    for name, (folder, audio, meta) in sounds.items():
        path = ROOT / folder / f"{name}.wav"
        save(path, audio)
        manifest[name] = {"file": f"{folder}/{name}.wav", "seconds": round(audio.shape[-1] / SR, 3), **meta}
    (ROOT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")

    board, labels, at = [], [], 0.0
    gap = np.zeros((2, n(1.0)))
    for name, (_folder, audio, _meta) in sounds.items():
        stereo = audio if audio.ndim == 2 else np.stack([audio, audio])
        labels.append(f"{at:.3f}\t{at + stereo.shape[1] / SR:.3f}\t{name}")
        board += [stereo, gap]
        at += stereo.shape[1] / SR + 1.0
    save(ROOT / "SoundBoard.wav", np.concatenate(board, axis=1))
    (ROOT / "SoundBoard_labels.txt").write_text("\n".join(labels) + "\n")

    review(sounds)
    return manifest


def review(sounds):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    names = list(sounds)
    cols = 4
    rows = -(-len(names) // cols)
    fig, axes = plt.subplots(rows, cols, figsize=(cols * 4.2, rows * 2.6))
    for ax, name in zip(axes.flat, names):
        audio = sounds[name][1]
        mono = audio.mean(axis=0) if audio.ndim == 2 else audio
        mono = mono[: n(12)]
        ax.specgram(mono + 1e-9, NFFT=1024, Fs=SR, noverlap=768, cmap="magma", vmin=-120)
        ax.set_ylim(0, 12000)
        ax.set_title(f"{name} ({audio.shape[-1] / SR:.1f}s)", fontsize=9)
        ax.tick_params(labelsize=7)
    for ax in list(axes.flat)[len(names):]:
        ax.axis("off")
    fig.tight_layout()
    (ROOT / "review").mkdir(exist_ok=True)
    fig.savefig(ROOT / "review" / "spectrograms.png", dpi=80)


if __name__ == "__main__":
    for name, info in build().items():
        print(f"{name:24s} {info['seconds']:6.2f}s  {info['file']}")
