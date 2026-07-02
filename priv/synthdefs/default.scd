// Soiva default SynthDef
// Load this in SuperCollider or let Soiva auto-load via sclang

s.waitForBoot {
    SynthDef(\default, { |out = 0, freq = 440, amp = 0.8, pan = 0, attack = 0.01, release = 0.5, gate = 1, cutoff = 2000, res = 0.3|
        var sig, env;
        env = EnvGen.kr(Env.perc(attack, release), doneAction: 2);
        sig = SinOsc.ar(freq, 0, amp);
        sig = sig + (Saw.ar(freq * 1.002, amp * 0.3));
        sig = RLPF.ar(sig, cutoff, res);
        sig = sig * env;
        sig = Pan2.ar(sig, pan);
        Out.ar(out, sig);
    }).add;

    SynthDef(\pad, { |out = 0, freq = 440, amp = 0.5, pan = 0, attack = 0.5, release = 2.0, gate = 1, cutoff = 1500, res = 0.4|
        var sig, env;
        env = EnvGen.kr(Env.perc(attack, release), doneAction: 2);
        sig = Saw.ar([freq, freq * 1.005], amp * 0.5);
        sig = Mix.ar(sig);
        sig = RLPF.ar(sig, cutoff, res);
        sig = sig * env;
        sig = Pan2.ar(sig, pan);
        Out.ar(out, sig);
    }).add;

    SynthDef(\pluck, { |out = 0, freq = 440, amp = 0.8, pan = 0, attack = 0.001, release = 0.3|
        var sig, env;
        env = EnvGen.kr(Env.perc(attack, release), doneAction: 2);
        sig = Pluck.ar(WhiteNoise.ar(amp), Impulse.kr(0), freq.reciprocal, freq.reciprocal, 5, 0.5);
        sig = sig * env;
        sig = Pan2.ar(sig, pan);
        Out.ar(out, sig);
    }).add;

    // --- drum voices ---

    SynthDef(\kick, { |out = 0, freq = 55, amp = 0.9, pan = 0, attack = 0.001, release = 0.3|
        var env, fenv, sig;
        env = EnvGen.kr(Env.perc(attack, release), doneAction: 2);
        fenv = (EnvGen.kr(Env.perc(0.001, 0.06)) * 48) + freq;
        sig = SinOsc.ar(fenv, 0, amp);
        sig = (sig * 1.2).tanh;
        sig = sig * env;
        Out.ar(out, Pan2.ar(sig, pan));
    }).add;

    SynthDef(\snare, { |out = 0, freq = 220, amp = 0.7, pan = 0, attack = 0.001, release = 0.2|
        var env, noise, tone, sig;
        env = EnvGen.kr(Env.perc(attack, release), doneAction: 2);
        noise = HPF.ar(WhiteNoise.ar(amp), 1500) * EnvGen.kr(Env.perc(0.001, release * 0.8));
        tone = SinOsc.ar(freq, 0, amp * 0.5) * EnvGen.kr(Env.perc(0.001, 0.1));
        sig = (noise + tone) * env;
        Out.ar(out, Pan2.ar(sig, pan));
    }).add;

    SynthDef(\hat, { |out = 0, freq = 8000, amp = 0.4, pan = 0, attack = 0.001, release = 0.05|
        var env, sig;
        env = EnvGen.kr(Env.perc(attack, release), doneAction: 2);
        sig = HPF.ar(WhiteNoise.ar(amp), 6000) * env;
        Out.ar(out, Pan2.ar(sig, pan));
    }).add;

    SynthDef(\clap, { |out = 0, freq = 1000, amp = 0.6, pan = 0, attack = 0.001, release = 0.3|
        var env, sig;
        env = EnvGen.kr(Env.perc(attack, release), doneAction: 2);
        sig = BPF.ar(WhiteNoise.ar(amp), 1200, 0.6) * env;
        Out.ar(out, Pan2.ar(sig, pan));
    }).add;

    "Soiva SynthDefs loaded.".postln;
};
