"""Test sounds for tools/simulator_run.sh: make_tones.py <folder>"""
import math, struct, sys, wave
def write(name, parts, rate=44100):
    with wave.open(f"{sys.argv[1]}/{name}.wav", "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(rate)
        n = 0
        for seconds, amp in parts:
            out = bytearray()
            for _ in range(int(seconds * rate)):
                v = int(32767 * amp * math.sin(2 * math.pi * 1000 * n / rate)); n += 1
                out += struct.pack("<hh", v, v)
            w.writeframes(bytes(out))
write("quiet", [(5, 0.1)])
write("loud", [(5, 0.8)])
write("song", [(2, 0), (24, 0.1), (3, 0)])
