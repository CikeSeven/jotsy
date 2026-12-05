import 'package:node_diary/ui/todos/controllers/todo_focus_sound.dart';

/// 不出声的专注声音引擎：只记下各种声音被要求播了几次、音量与环境声。
class FakeTodoFocusSoundEngine implements TodoFocusSoundEngine {
  String ambience = 'none';
  double ambienceVolume = 0.6;
  double chimeVolume = 0.7;
  double tickVolume = 0.5;
  int chimeCount = 0;
  int tickCount = 0;
  int clickCount = 0;

  @override
  Future<void> setAmbienceVolume(double v) async => ambienceVolume = v;

  @override
  Future<void> setChimeVolume(double v) async => chimeVolume = v;

  @override
  Future<void> setTickVolume(double v) async => tickVolume = v;

  @override
  Future<void> setAmbience(String id) async => ambience = id;

  @override
  Future<void> stopAmbience() async => ambience = 'none';

  @override
  Future<void> playChime({required bool isBreak}) async => chimeCount++;

  @override
  Future<void> playTick({required bool high}) async => tickCount++;

  @override
  Future<void> playClick({required bool major}) async => clickCount++;

  @override
  Future<void> dispose() async {}
}
