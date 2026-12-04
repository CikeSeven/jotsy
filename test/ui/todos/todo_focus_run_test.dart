import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_audio_synth.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_sound.dart';
import 'package:node_diary/ui/todos/models/todo_focus_run.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/core/services/todo_reminders/todo_focus_format.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_focus_motion.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_shapes.dart';

/// 专注计时的墙钟推算、设置全字段容错差量编解码、18 种有机形状采样与
/// 纯 Dart WAV 音频合成。
void main() {
  final start = DateTime(2026, 11, 28, 9);
  TodoFocusRun run({int planned = 1500}) => TodoFocusRun(
    phase: TodoFocusPhase.focus,
    todoId: 't1',
    title: '写报告',
    round: 1,
    startedAt: start,
    plannedSeconds: planned,
  );
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));

  test('remaining time follows the wall clock and skips pauses', () {
    var r = run();
    expect(r.remaining(at(600)), 900);
    r = r.pause(at(600));
    expect(r.remaining(at(1200)), 900, reason: '暂停时不走');
    expect(r.finished(at(99999)), isFalse, reason: '暂停中的不算走完');
    r = r.resume(at(1200));
    expect(r.pausedSeconds, 600);
    expect(r.remaining(at(1500)), 600);
    expect(r.endsAt, at(2100));
    expect(r.finished(at(2100)), isTrue);
    expect(r.elapsed(at(9999)), 1500, reason: '不超过计划时长');
  });

  test('a clock set back counts as nothing elapsed', () {
    final r = run();
    expect(r.elapsed(start.subtract(const Duration(hours: 1))), 0);
    expect(
      r.pause(at(60)).resume(at(30)).pausedSeconds,
      0,
      reason: '往回拨的暂停不算负数',
    );
  });

  test(
    'extending adds five minutes up to the cap and withTodo preserves timing',
    () {
      expect(run().extend().plannedSeconds, 1800);
      expect(run(planned: 240 * 60 - 60).extend().plannedSeconds, 240 * 60);
      final paused = run().pause(at(10)).extend();
      expect(paused.paused, isTrue, reason: '暂停中加时仍是暂停');
      final relinked = paused.withTodo(todoId: 't2', title: '新任务');
      expect(relinked.todoId, 't2');
      expect(relinked.title, '新任务');
      expect(relinked.pausedAt, paused.pausedAt);
      expect(relinked.plannedSeconds, paused.plannedSeconds);
    },
  );

  test('saved runs round-trip; bad data reads as no run', () {
    final r = run().pause(at(42));
    expect(TodoFocusRun.fromJson(r.toJson()), r);
    expect(TodoFocusRun.fromJson(<String, Object?>{'phase': 'focus'}), isNull);
    expect(
      TodoFocusRun.fromJson(<String, Object?>{...r.toJson(), 'planned': 0}),
      isNull,
    );
    expect(TodoFocusRun.fromJson('x'), isNull);
    const ended = TodoFocusEnded(
      phase: TodoFocusPhase.focus,
      todoId: null,
      title: '',
      round: 2,
      focusedSeconds: 1500,
    );
    final back = TodoFocusEnded.fromJson(ended.toJson())!;
    expect(
      (back.phase, back.round, back.focusedSeconds),
      (TodoFocusPhase.focus, 2, 1500),
    );
  });

  test('rounds cycle and every fourth focus earns a long break', () {
    const settings = TodoFocusSettings();
    TodoFocusEnded ended(TodoFocusPhase phase, int round) => TodoFocusEnded(
      phase: phase,
      todoId: null,
      title: '',
      round: round,
      focusedSeconds: 0,
    );
    expect(
      ended(TodoFocusPhase.focus, 3).nextBreak(settings),
      TodoFocusPhase.shortBreak,
    );
    expect(
      ended(TodoFocusPhase.focus, 4).nextBreak(settings),
      TodoFocusPhase.longBreak,
    );
    expect(ended(TodoFocusPhase.shortBreak, 2).nextRound(settings), 3);
    expect(ended(TodoFocusPhase.longBreak, 4).nextRound(settings), 1);
    expect(ended(TodoFocusPhase.focus, 4).nextRound(settings), 1);
  });

  test('focus settings decode tolerantly and serialize only non-default diffs', () {
    final settings = TodoSettings.decode(
      '{"focus": {'
      '"focusMinutes": 35, '
      '"shortBreakMinutes": 7, '
      '"longBreakEvery": 3, '
      '"holdToStop": false, '
      '"appearance": {"dial": "liquid", "seed": "teal", "shapes": {"focus": "clover8", "done": "invalid"}}, '
      '"digits": {"weight": 763, "width": 112, "scale": 1.15, "mode": "countup", "seconds": false}, '
      '"motion": {"scheme": "standard", "wave": 1.4, "spin": 99}, '
      '"sound": {"ambience": "rain", "ambienceVolume": 0.35, "chimeVolume": 0.85, "tickVolume": 0.25, "tick": true}'
      '}}',
    );
    final f = settings.focus;
    expect(f.focusMinutes, 35, reason: '5-120 内 5 的倍数有效');
    expect(f.shortBreakMinutes, 5, reason: '不在可选值里回到默认');
    expect(f.longBreakEvery, 3);
    expect(f.holdToStop, isFalse);
    expect(f.appearance.dial, TodoFocusDialStyle.liquid);
    expect(f.appearance.seed, TodoFocusSeed.teal);
    expect(f.appearance.shapes.focus, TodoFocusShape.clover8);
    expect(f.appearance.shapes.done, TodoFocusShape.softBurst);
    expect(f.digits.weight, 760, reason: '对齐到 10 步进');
    expect(f.digits.width, 112);
    expect(f.digits.scale, 1.15);
    expect(f.digits.mode, TodoFocusDigitMode.countup);
    expect(f.digits.seconds, isFalse);
    expect(f.motion.scheme, TodoFocusMotionScheme.standard);
    expect(f.motion.wave, 1.4);
    expect(f.motion.spin, 1.0, reason: '越界回到默认');
    expect(f.sound.ambience, TodoFocusAmbience.rain);
    expect(f.sound.ambienceVolume, 0.35);
    expect(f.sound.chimeVolume, 0.85);
    expect(f.sound.tickVolume, 0.25);
    expect(f.sound.tick, isTrue);

    // 兼容旧版单一 volume 字段：缺省各通道独立音量时回退到旧值。
    final legacySound = TodoSettings.decode(
      '{"focus": {"sound": {"volume": 0.45}}}',
    ).focus.sound;
    expect(legacySound.ambienceVolume, 0.45);
    expect(legacySound.chimeVolume, 0.45);
    expect(legacySound.tickVolume, 0.45);

    expect(TodoSettings.defaults.encode(), isNull);
    expect(TodoFocusSettings.defaults.toJson(), isEmpty);
    final diff = f.toJson();
    expect(diff.containsKey('shortBreakMinutes'), isFalse, reason: '默认值不写出');
    final again = TodoSettings.decode(settings.encode());
    expect(again.focus, f);

    // 非 5 的倍数或越界 focusMinutes 回到默认 25。
    final badFocus = TodoSettings.decode('{"focus": {"focusMinutes": 17}}');
    expect(badFocus.focus.focusMinutes, 25);
    final tooLong = TodoSettings.decode('{"focus": {"focusMinutes": 180}}');
    expect(tooLong.focus.focusMinutes, 25);
  });

  test('presets apply and match cleanly', () {
    for (final preset in TodoFocusPreset.values) {
      final applied = preset.applyTo(TodoFocusSettings.defaults);
      expect(preset.matches(applied), isTrue);
      final encoded = jsonEncode(<String, Object?>{'focus': applied.toJson()});
      final decoded = TodoSettings.decode(encoded).focus;
      expect(preset.matches(decoded), isTrue);
    }
  });

  test('all 18 shapes build normalized polar radii and morph smoothly', () {
    for (final shape in TodoFocusShape.values) {
      final r = TodoFocusShapes.radiiOf(shape);
      expect(r.length, kFocusShapeSamples);
      var maxVal = 0.0;
      for (final v in r) {
        expect(v, greaterThan(0.25));
        if (v > maxVal) maxVal = v;
      }
      expect(maxVal, closeTo(1.0, 1e-4));
    }
    final morph = FocusShapeMorph(TodoFocusShape.cookie12);
    expect(
      morph.set(TodoFocusShape.flower, FocusMotionSpec.expressive.def),
      isTrue,
    );
    morph.step(0.05);
    expect(morph.isSettled, isFalse);
    morph.step(0.1, reduceMotion: true);
    expect(morph.isSettled, isTrue);
  });

  test('pure Dart WAV audio synthesizer produces valid RIFF/WAVE payloads', () {
    for (final id in <String>['rain', 'ocean', 'brown', 'fire']) {
      final wav = TodoFocusAudioSynth.buildAmbienceWav(id);
      expect(wav.length, greaterThan(44 + 40000));
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    }
    final chime = TodoFocusAudioSynth.buildChimeWav(isBreak: false);
    expect(String.fromCharCodes(chime.sublist(0, 4)), 'RIFF');
    expect(chime.length, greaterThan(44 + 20000));
    final click = TodoFocusAudioSynth.buildClickWav(freq: 2300);
    expect(String.fromCharCodes(click.sublist(0, 4)), 'RIFF');
  });

  test('short sfx audio context does not steal focus from ambience', () {
    final sfx = LocalTodoFocusSoundEngine.sfxAudioContext;
    final amb = LocalTodoFocusSoundEngine.ambienceAudioContext;
    expect(sfx.android.audioFocus, AndroidAudioFocus.none);
    expect(sfx.android.usageType, AndroidUsageType.media);
    expect(sfx.iOS.options, contains(AVAudioSessionOptions.mixWithOthers));
    expect(amb.iOS.options, contains(AVAudioSessionOptions.mixWithOthers));
  });

  test('clock and duration formatting', () {
    expect(TodoFocusFormat.clock(1500), '25:00');
    expect(TodoFocusFormat.clock(3725), '1:02:05');
    expect(TodoFocusFormat.clock(-3), '00:00');
  });
}
