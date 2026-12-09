"""Make synthetic Japanese phrases with reproducible gaps. No microphone access."""
from pathlib import Path
import array
import subprocess
import sys
import wave

dest = Path(sys.argv[1])
rate = 48000


def synthesize(text):
    aiff = dest.parent / 'part.aiff'
    wav = dest.parent / 'part.wav'
    subprocess.run(['say', '-v', 'Kyoko', '-r', '190', '-o', str(aiff), text], check=True)
    subprocess.run(['afconvert', '-f', 'WAVE', '-d', 'LEI16@48000', '-c', '1', str(aiff), str(wav)], check=True)
    with wave.open(str(wav)) as f:
        data = array.array('h', f.readframes(f.getnframes()))
    aiff.unlink()
    wav.unlink()
    first = next(i for i, v in enumerate(data) if abs(v) > 120)
    last = next(i for i in reversed(range(len(data))) if abs(data[i]) > 120)
    return data[max(0, first - 720):last + 721].tobytes()


for fixture, gap_ms, parts in [
    ('onset-phrase', 380, ['特に最初の', '音を', '落とさなくなりました']),
    ('format-phrase', 460, ['音声入力の', '句点と', '改行が多いです']),
    ('phrase-join', 350, ['来週の打ち合わせの', '資料を', '送ってください']),
    ('two-sentences', 1600, ['面白いよね', '次の予定を確認します']),
    ('recognition', 420, ['音声入力の精度を', '改善したいです']),
]:
    with wave.open(str(dest / (fixture + '.wav')), 'wb') as f:
        f.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
        f.writeframes(bytes(2 * rate * gap_ms // 1000).join(map(synthesize, parts)))
