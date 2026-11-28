import 'dart:math' as math;
import 'dart:typed_data';

/// 专注页音频的纯 Dart PCM/WAV 合成器（无外部依赖，跨平台通用）。
///
/// 针对手机扬声器与耳机频响做过专门声学塑形：
/// - 雨声（12s 真无缝循环）：克制柔和的远景雨幕（含自然微风慢起伏）作为丝绒底衬，
///   前景由高密度树叶/地面落雨微粒、窗面低中频轻叩水滴与 Minnaert 气泡微上滑共振
///   水珠构成清晰立体纹理，去除 5kHz 以上刺耳白噪嘶声与平坦噪声墙感；
/// - 海浪（11.76s 完整潮汐周期）：涌浪低频底音 + 滞后波峰的沙滩退潮细浪泡沫；
/// - 棕噪（8s 真无缝循环）：去直流漂移 + 四阶温暖低通，外放圆润不破音；
/// - 篝火（8s 真无缝循环）：火焰慢曳低燃 + 清晰木柴劈裂中频脉冲 + 稀疏火星噼啪；
/// - 全部环境声采用“多采样 250ms 后等功率 sin/cos 叠加截断”实现零跳变无缝循环，
///   并统一 RMS 响度归一化与软饱和防削波；
/// - 提示音：专注完成 4 音阶、休息完成 3 音阶正弦泛音钟声；
/// - 滴答与拨盘声：指数衰减三角波脉冲。
abstract final class TodoFocusAudioSynth {
  static const int sampleRate = 22050;
  static const int _loopFadeSamples = 5512; // ~250ms

  /// 生成无缝循环的环境声 16-bit mono WAV 字节流。
  static Uint8List buildAmbienceWav(String id) {
    final samples = switch (id) {
      'rain' => _buildRain(),
      'ocean' => _buildOcean(),
      'brown' => _buildBrown(),
      'fire' => _buildFire(),
      _ => Float64List(0),
    };
    return _encodeWav16Mono(samples);
  }

  /// 生成结束提示音 WAV（[isBreak] 区分专注完成 / 休息完成两段旋律）。
  static Uint8List buildChimeWav({required bool isBreak}) {
    final notes = isBreak
        ? const <double>[587.33, 783.99, 987.77]
        : const <double>[523.25, 659.25, 783.99, 1046.5];
    final totalSeconds = notes.length * 0.13 + 1.85;
    final n = (sampleRate * totalSeconds).round();
    final out = Float64List(n);
    const partials = <(double, double)>[
      (1.0, 0.24),
      (2.01, 0.065),
      (3.98, 0.025),
    ];

    for (var i = 0; i < notes.length; i++) {
      final start = (i * 0.13 * sampleRate).round();
      final freq = notes[i];
      for (final (mult, amp) in partials) {
        final dur = 1.5 / mult + 0.2;
        final len = (dur * sampleRate).round();
        final omega = 2 * math.pi * freq * mult / sampleRate;
        const attackSamples = 132; // ~6ms
        for (var j = 0; j < len && start + j < n; j++) {
          final env = j < attackSamples
              ? j / attackSamples
              : math.exp(-6.5 * (j - attackSamples) / len);
          out[start + j] += amp * env * math.sin(omega * j);
        }
      }
    }
    return _encodeWav16Mono(out);
  }

  /// 生成单声轻响 WAV（秒针滴答或拨盘档位轻嗒）。
  static Uint8List buildClickWav({
    required double freq,
    double gain = 0.14,
    double durationSeconds = 0.035,
  }) {
    final n = (sampleRate * (durationSeconds + 0.015)).round();
    final len = (sampleRate * durationSeconds).round();
    final out = Float64List(n);
    var phase = 0.0;
    for (var i = 0; i < len; i++) {
      final u = i / len;
      final f = freq * math.pow(0.55, u);
      phase += f / sampleRate;
      final frac = phase - phase.floor();
      // 三角波 [-1, 1]
      final tri = 4 * (frac < 0.5 ? frac : 1 - frac) - 1;
      final env = gain * math.exp(-7.0 * u);
      out[i] = tri * env;
    }
    return _encodeWav16Mono(out);
  }

  static Float64List _buildRain() {
    const secs = 12.0;
    final n = (sampleRate * secs).round();
    final total = n + _loopFadeSamples;
    final rng = math.Random(104729);

    // 1. 远景柔和雨幕（克制底衬，不盖过雨滴，不留 4.5kHz+ 刺耳静电嘶声）。
    final bed = _pinkNoise(total, rng);
    _Biquad.highpass(260, 0.707).processInPlace(bed);
    _Biquad.lowpass(1900, 0.707).processInPlace(bed);
    _Biquad.lowpass(2400, 0.707).processInPlace(bed);

    // 轻柔窗外低频底韵，保持克制避免闷浊轰鸣。
    final warmth = _brownNoise(total, rng);
    _Biquad.highpass(110, 0.707).processInPlace(warmth);
    _Biquad.lowpass(360, 0.707).processInPlace(warmth);

    final raw = Float64List(total);
    for (var i = 0; i < total; i++) {
      final p = 2 * math.pi * (i % n) / n;
      // 缓慢微风起伏，让雨帘有呼吸感而非机械稳态噪。
      final gust = 0.76 + 0.16 * math.sin(p) + 0.08 * math.sin(3 * p + 1.1);
      raw[i] = bed[i] * 0.16 * gust + warmth[i] * 0.08 * (0.85 + 0.15 * gust);
    }

    // 2. 中景密集落雨纹理（树叶与地面淅沥雨点，~75 颗/秒）：
    //    在克制的底衬上织出明显可辨的颗粒雨滴声，带轻度自然聚簇与幂律强弱分布。
    final patterCount = (secs * 75).round();
    var clusterAnchor = 0;
    for (var d = 0; d < patterCount; d++) {
      final start = (d % 4 == 0)
          ? (clusterAnchor = rng.nextInt(n))
          : (clusterAnchor + rng.nextInt((sampleRate * 0.18).round())) % n;
      final u = rng.nextDouble();
      // 集中在 750Hz..3400Hz 柔和自然雨点频段。
      final freq = 750 * math.pow(4.5, u).toDouble();
      final q = 1.9 + rng.nextDouble() * 2.4;
      final amp = 0.09 + 0.42 * math.pow(rng.nextDouble(), 2.0).toDouble();
      final dur = 0.004 + rng.nextDouble() * 0.011;
      _addRainPatterGrain(
        raw,
        loopLen: n,
        start: start,
        durSeconds: dur,
        gain: amp,
        filter: _Biquad.bandpass(freq, q),
        rng: rng,
      );
    }

    // 3. 窗面/屋檐温润低中频雨点（~9 颗/秒），营造“室内听窗外落雨”的实感。
    final thudCount = (secs * 9).round();
    for (var d = 0; d < thudCount; d++) {
      final start = rng.nextInt(n);
      final freq = 340 + rng.nextDouble() * 440;
      final gain = 0.10 + 0.22 * math.pow(rng.nextDouble(), 1.7).toDouble();
      final dur = 0.009 + rng.nextDouble() * 0.014;
      _addRainPatterGrain(
        raw,
        loopLen: n,
        start: start,
        durSeconds: dur,
        gain: gain,
        filter: _Biquad.bandpass(freq, 2.5),
        rng: rng,
      );
    }

    // 4. 近景真实水滴（Minnaert 气泡微上滑共振，~7 颗/秒）：
    //    为雨声注入清透湿润的水珠辨识度，绝不会像收音机杂音。
    final dropCount = (secs * 7).round();
    for (var d = 0; d < dropCount; d++) {
      final start = rng.nextInt(n);
      final f0 = 850 * math.pow(2.6, rng.nextDouble()).toDouble();
      final dur = 0.014 + rng.nextDouble() * 0.018;
      final gain = 0.035 + 0.095 * math.pow(rng.nextDouble(), 1.8).toDouble();
      _addWaterDropBubble(
        raw,
        loopLen: n,
        start: start,
        baseFreq: f0,
        durSeconds: dur,
        gain: gain,
        rng: rng,
      );
    }

    // 5. 全局温柔空气塑形：干净滤除直流与 >4600Hz 刺耳高频，真无缝循环截断并统一响度。
    _Biquad.highpass(90, 0.707).processInPlace(raw);
    _Biquad.lowpass(4400, 0.707).processInPlace(raw);
    final out = _crossfadeAndTrimLoop(raw, loopLen: n);
    _normalizeRms(out, targetRms: 0.13);
    return out;
  }

  static Float64List _buildOcean() {
    // 对齐 0.085Hz 潮汐周期（约 11.76 秒），循环衔接无波幅跳变。
    const secs = 1 / 0.085;
    final n = (sampleRate * secs).round();
    final total = n + _loopFadeSamples;
    final rng = math.Random(224737);

    final swellLow = _brownNoise(total, rng);
    _Biquad.highpass(75, 0.707).processInPlace(swellLow);
    _Biquad.lowpass(620, 0.707).processInPlace(swellLow);

    // 拍岸后退潮的细碎沙滩浪花（波峰滞后主浪约 0.15 周期，手机外放清晰可辨）。
    final foam = _pinkNoise(total, rng);
    _Biquad.highpass(650, 0.707).processInPlace(foam);
    _Biquad.lowpass(2800, 0.707).processInPlace(foam);
    _Biquad.lowpass(3400, 0.707).processInPlace(foam);

    final raw = Float64List(total);
    for (var i = 0; i < total; i++) {
      final phase = 2 * math.pi * (i % n) / n;
      final swell = 0.45 + 0.45 * math.sin(phase);
      final wash = math.pow(
        (0.5 + 0.5 * math.sin(phase - 0.95)).clamp(0.0, 1.0),
        1.7,
      );
      raw[i] = swellLow[i] * swell * 0.56 + foam[i] * (0.05 + 0.28 * wash);
    }
    final out = _crossfadeAndTrimLoop(raw, loopLen: n);
    _normalizeRms(out, targetRms: 0.13);
    return out;
  }

  static Float64List _buildBrown() {
    const secs = 8.0;
    final n = (sampleRate * secs).round();
    final total = n + _loopFadeSamples;
    final rng = math.Random(350377);
    final raw = _brownNoise(total, rng);
    // 去超低频漂移并做四阶温暖低通，手机外放顺滑不轰头。
    _Biquad.highpass(75, 0.707).processInPlace(raw);
    _Biquad.lowpass(540, 0.707).processInPlace(raw);
    _Biquad.lowpass(800, 0.707).processInPlace(raw);
    final out = _crossfadeAndTrimLoop(raw, loopLen: n);
    _normalizeRms(out, targetRms: 0.13);
    return out;
  }

  static Float64List _buildFire() {
    const secs = 8.0;
    final n = (sampleRate * secs).round();
    final total = n + _loopFadeSamples;
    final rng = math.Random(479909);

    final rumble = _brownNoise(total, rng);
    _Biquad.highpass(85, 0.707).processInPlace(rumble);
    _Biquad.lowpass(360, 0.707).processInPlace(rumble);

    final raw = Float64List(total);
    for (var i = 0; i < total; i++) {
      final p = 2 * math.pi * (i % n) / n;
      final flicker =
          0.78 + 0.14 * math.sin(3 * p) + 0.08 * math.sin(7 * p + 0.7);
      raw[i] = rumble[i] * 0.42 * flicker;
    }

    // 中频木柴劈裂闷响（~5 次/秒）
    final crackCount = (secs * 5).round();
    for (var d = 0; d < crackCount; d++) {
      final start = rng.nextInt(n);
      final freq = 750 + rng.nextDouble() * 1100;
      final gain = 0.14 + 0.30 * math.pow(rng.nextDouble(), 1.7).toDouble();
      final dur = 0.005 + rng.nextDouble() * 0.010;
      _addNoiseGrain(
        raw,
        loopLen: n,
        start: start,
        durSeconds: dur,
        gain: gain,
        filter: _Biquad.bandpass(freq, 2.0),
        rng: rng,
      );
    }

    // 高频清脆火星噼啪（~8 次/秒）
    final sparkCount = (secs * 8).round();
    for (var d = 0; d < sparkCount; d++) {
      final start = rng.nextInt(n);
      final freq = 2200 + rng.nextDouble() * 2600;
      final gain = 0.14 + 0.34 * math.pow(rng.nextDouble(), 1.9).toDouble();
      final dur = 0.003 + rng.nextDouble() * 0.008;
      _addNoiseGrain(
        raw,
        loopLen: n,
        start: start,
        durSeconds: dur,
        gain: gain,
        filter: _Biquad.bandpass(freq, 1.8),
        rng: rng,
      );
    }

    _Biquad.lowpass(5000, 0.707).processInPlace(raw);
    final out = _crossfadeAndTrimLoop(raw, loopLen: n);
    _normalizeRms(out, targetRms: 0.13);
    return out;
  }

  /// 带短促起音（~1ms）的落雨微粒：同时写入尾部淡化区确保循环边缘粒子不中断。
  static void _addRainPatterGrain(
    Float64List target, {
    required int loopLen,
    required int start,
    required double durSeconds,
    required double gain,
    required _Biquad filter,
    required math.Random rng,
  }) {
    final len = math.max(24, (sampleRate * durSeconds).round());
    final buf = Float64List(len);
    for (var i = 0; i < len; i++) {
      buf[i] = rng.nextDouble() * 2 - 1;
    }
    filter.processInPlace(buf);
    final attack = math.max(4, math.min(22, len ~/ 5));
    for (var i = 0; i < len; i++) {
      final env = i < attack
          ? (i / attack)
          : math.exp(-5.6 * (i - attack) / (len - attack));
      final sample = buf[i] * gain * env;
      final pos = (start + i) % loopLen;
      target[pos] += sample;
      if (pos < target.length - loopLen) {
        target[loopLen + pos] += sample;
      }
    }
  }

  /// Minnaert 气泡共振水滴：极短水面撞击 + 频率微上滑的正弦衰减气泡音。
  static void _addWaterDropBubble(
    Float64List target, {
    required int loopLen,
    required int start,
    required double baseFreq,
    required double durSeconds,
    required double gain,
    required math.Random rng,
  }) {
    final len = math.max(64, (sampleRate * durSeconds).round());
    final attack = math.max(8, (sampleRate * 0.0014).round());
    var phase = rng.nextDouble() * 2 * math.pi;
    for (var i = 0; i < len; i++) {
      final u = i / len;
      final freq = baseFreq * (1.0 + 0.28 * math.sqrt(u));
      phase += 2 * math.pi * freq / sampleRate;
      final env = i < attack
          ? (i / attack)
          : math.exp(-7.0 * (i - attack) / (len - attack));
      final splash = i < attack * 2
          ? (rng.nextDouble() * 2 - 1) * 0.25 * (1 - i / (attack * 2))
          : 0.0;
      final sample = (math.sin(phase) * env + splash) * gain;
      final pos = (start + i) % loopLen;
      target[pos] += sample;
      if (pos < target.length - loopLen) {
        target[loopLen + pos] += sample;
      }
    }
  }

  static void _addNoiseGrain(
    Float64List target, {
    required int loopLen,
    required int start,
    required double durSeconds,
    required double gain,
    required _Biquad filter,
    required math.Random rng,
  }) {
    final len = math.max(16, (sampleRate * durSeconds).round());
    final buf = Float64List(len);
    for (var i = 0; i < len; i++) {
      buf[i] = rng.nextDouble() * 2 - 1;
    }
    filter.processInPlace(buf);
    for (var i = 0; i < len; i++) {
      final env = gain * math.exp(-6.5 * i / len);
      final sample = buf[i] * env;
      final pos = (start + i) % loopLen;
      target[pos] += sample;
      if (pos < target.length - loopLen) {
        target[loopLen + pos] += sample;
      }
    }
  }

  static Float64List _brownNoise(int n, math.Random rng) {
    final out = Float64List(n);
    var last = 0.0;
    for (var i = 0; i < n; i++) {
      final w = rng.nextDouble() * 2 - 1;
      last = (last + 0.02 * w) / 1.02;
      out[i] = last * 3.2;
    }
    return out;
  }

  static Float64List _pinkNoise(int n, math.Random rng) {
    final out = Float64List(n);
    double b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0;
    for (var i = 0; i < n; i++) {
      final w = rng.nextDouble() * 2 - 1;
      b0 = 0.99886 * b0 + w * 0.0555179;
      b1 = 0.99332 * b1 + w * 0.0750759;
      b2 = 0.96900 * b2 + w * 0.1538520;
      b3 = 0.86650 * b3 + w * 0.3104856;
      b4 = 0.55000 * b4 + w * 0.5329522;
      b5 = -0.7616 * b5 - w * 0.0168980;
      out[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.11;
      b6 = w * 0.115926;
    }
    return out;
  }

  /// 真无缝循环裁剪：把超出 [loopLen] 的尾部淡化区以等功率（sin/cos）叠回头部并截断。
  ///
  /// 这样 `out[loopLen - 1]`（即 `raw[loopLen - 1]`）回绕到 `out[0]`（即 `raw[loopLen]`）
  /// 时是连续相邻采样点，零跳变、无爆音、无回声。
  static Float64List _crossfadeAndTrimLoop(
    Float64List raw, {
    required int loopLen,
  }) {
    final fade = math.min(raw.length - loopLen, loopLen ~/ 4);
    final out = Float64List(loopLen);
    for (var i = 0; i < fade; i++) {
      final theta = (math.pi / 2) * (i / fade);
      out[i] = raw[i] * math.sin(theta) + raw[loopLen + i] * math.cos(theta);
    }
    for (var i = fade; i < loopLen; i++) {
      out[i] = raw[i];
    }
    return out;
  }

  /// 统一环境声 RMS 响度并做软限幅，切换不同环境声时音量一致且不削波。
  static void _normalizeRms(Float64List samples, {required double targetRms}) {
    if (samples.isEmpty) return;
    var sumSq = 0.0;
    for (var i = 0; i < samples.length; i++) {
      sumSq += samples[i] * samples[i];
    }
    final rms = math.sqrt(sumSq / samples.length);
    if (rms < 1e-6) return;
    final scale = targetRms / rms;
    for (var i = 0; i < samples.length; i++) {
      final v = samples[i] * scale;
      final absV = v.abs();
      samples[i] = absV <= 0.72
          ? v
          : v.sign * (0.72 + 0.24 * (1 - math.exp(-(absV - 0.72) / 0.24)));
    }
  }

  static Uint8List _encodeWav16Mono(Float64List samples) {
    final dataLen = samples.length * 2;
    final bytes = ByteData(44 + dataLen);
    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        bytes.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    bytes.setUint32(4, 36 + dataLen, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little); // PCM header size
    bytes.setUint16(20, 1, Endian.little); // PCM format
    bytes.setUint16(22, 1, Endian.little); // mono
    bytes.setUint32(24, sampleRate, Endian.little);
    bytes.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    bytes.setUint16(32, 2, Endian.little); // block align
    bytes.setUint16(34, 16, Endian.little); // bits per sample
    writeAscii(36, 'data');
    bytes.setUint32(40, dataLen, Endian.little);

    for (var i = 0; i < samples.length; i++) {
      final s = samples[i].clamp(-0.98, 0.98);
      bytes.setInt16(44 + i * 2, (s * 32767).round(), Endian.little);
    }
    return bytes.buffer.asUint8List();
  }
}

/// 标准二阶 IIR（RBJ Audio EQ Cookbook）数字滤波器。
class _Biquad {
  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  factory _Biquad.lowpass(double freq, double q) {
    final w0 = 2 * math.pi * freq / TodoFocusAudioSynth.sampleRate;
    final cosW = math.cos(w0);
    final alpha = math.sin(w0) / (2 * q);
    final a0 = 1 + alpha;
    return _Biquad(
      (1 - cosW) / 2 / a0,
      (1 - cosW) / a0,
      (1 - cosW) / 2 / a0,
      -2 * cosW / a0,
      (1 - alpha) / a0,
    );
  }

  factory _Biquad.highpass(double freq, double q) {
    final w0 = 2 * math.pi * freq / TodoFocusAudioSynth.sampleRate;
    final cosW = math.cos(w0);
    final alpha = math.sin(w0) / (2 * q);
    final a0 = 1 + alpha;
    return _Biquad(
      (1 + cosW) / 2 / a0,
      -(1 + cosW) / a0,
      (1 + cosW) / 2 / a0,
      -2 * cosW / a0,
      (1 - alpha) / a0,
    );
  }

  factory _Biquad.bandpass(double freq, double q) {
    final w0 = 2 * math.pi * freq / TodoFocusAudioSynth.sampleRate;
    final cosW = math.cos(w0);
    final alpha = math.sin(w0) / (2 * q);
    final a0 = 1 + alpha;
    return _Biquad(
      alpha / a0,
      0,
      -alpha / a0,
      -2 * cosW / a0,
      (1 - alpha) / a0,
    );
  }

  final double b0, b1, b2, a1, a2;

  void processInPlace(Float64List data) {
    double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    for (var i = 0; i < data.length; i++) {
      final x0 = data[i];
      final y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = x0;
      y2 = y1;
      y1 = y0;
      data[i] = y0;
    }
  }
}
