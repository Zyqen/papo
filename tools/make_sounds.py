"""Gera os sons do Papo (originais, sintetizados) em assets/sounds."""
import math, struct, wave, sys, os

RATE = 44100
out = sys.argv[1] if len(sys.argv) > 1 else 'assets/sounds'
os.makedirs(out, exist_ok=True)

def env(i, n, attack=0.01, release=0.25):
    t = i / RATE; dur = n / RATE
    a = min(1.0, t / attack) if attack > 0 else 1.0
    r = min(1.0, (dur - t) / release) if release > 0 else 1.0
    return max(0.0, min(a, r))

def tone(freqs, dur, vol=0.5, attack=0.01, release=0.2, harmonics=(1.0, 0.25, 0.08)):
    n = int(RATE * dur); s = []
    for i in range(n):
        t = i / RATE
        f = freqs(t) if callable(freqs) else freqs
        v = sum(h * math.sin(2 * math.pi * f * (k + 1) * t) for k, h in enumerate(harmonics))
        s.append(v * vol * env(i, n, attack, release) / sum(harmonics))
    return s

def silence(d): return [0.0] * int(RATE * d)

def save(name, samples):
    with wave.open(os.path.join(out, name), 'w') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, x)) * 32000)) for x in samples))

# Entrar na voz: duas notas subindo (Mi -> Si)
save('join.wav', tone(659.25, 0.09, 0.45, release=0.05) + tone(987.77, 0.16, 0.45))
# Sair da voz: duas notas descendo
save('leave.wav', tone(987.77, 0.09, 0.4, release=0.05) + tone(587.33, 0.18, 0.4))
# Mensagem: "plim" curto
save('message.wav', tone(lambda t: 1318.5 + 300 * math.exp(-t * 40), 0.14, 0.35, attack=0.003, release=0.12))
# Mutar / desmutar
save('mute.wav', tone(440, 0.07, 0.35, attack=0.003, release=0.05))
save('unmute.wav', tone(660, 0.07, 0.35, attack=0.003, release=0.05))
# Toque de chamada recebida: arpejo alegre, repete em loop
arp = []
for f in (523.25, 659.25, 783.99, 1046.5):
    arp += tone(f, 0.12, 0.5, attack=0.005, release=0.08)
save('ring.wav', arp + silence(0.12) + arp + silence(1.1))
# Chamando (som de espera): tom duplo suave
dual = [a + b for a, b in zip(tone(440, 0.9, 0.2, 0.05, 0.2, (1,)), tone(480, 0.9, 0.2, 0.05, 0.2, (1,)))]
save('calling.wav', dual + silence(2.0))
print('ok', sorted(os.listdir(out)))
