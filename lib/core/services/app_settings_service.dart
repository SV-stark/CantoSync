import 'dart:async';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:isar_community/isar.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:canto_sync/core/data/isar_provider.dart';
import 'package:canto_sync/core/services/media_service.dart';

part 'app_settings_service.freezed.dart';
part 'app_settings_service.g.dart';

enum AudioPreset {
  flat('Flat (Off)', ''),
  voiceEnhance(
    'Spoken Word (Optimized)',
    'equalizer=f=100:width_type=h:width=100:g=-10,equalizer=f=1000:width_type=h:width=500:g=4,equalizer=f=3000:width_type=h:width=1000:g=6',
  ),
  bassBoost('Bass Boost', 'bass=g=6'),
  trebleBoost('Treble Boost', 'treble=g=6');

  const AudioPreset(this.label, this.filter);

  final String label;
  final String filter;
}

enum PlayerThemeMode {
  standard('Standard'),
  trueBlack('True Black (OLED)'),
  adaptive('Adaptive (Cover Art)');

  const PlayerThemeMode(this.label);

  final String label;
}

@freezed
abstract class AppSettings with _$AppSettings {
  const factory AppSettings({
    @Default(ThemeMode.system) ThemeMode themeMode,
    @Default(AudioPreset.flat) AudioPreset audioPreset,
    @Default([]) List<String> libraryPaths,
    @Default(false) bool skipSilence,
    @Default(false) bool loudnessNormalization,
    @Default(false) bool dynamicNormalization,
    @Default(false) bool voiceClarity,
    @Default(false) bool monoAudio,
    @Default('auto') String audioDevice,
    @Default(PlayerThemeMode.standard) PlayerThemeMode playerThemeMode,
    @Default(true) bool showWaveform,
    @Default(true) bool showCoverReflection,
    @Default(15) int skipBackwardSeconds,
    @Default(30) int skipForwardSeconds,
    @Default(true) bool smartRewindEnabled,
    @Default(5) int smartRewindSeconds,
    @Default(false) bool autoPlayNextInSeries,
    @Default(30) int dailyGoalMinutes,
    double? windowWidth,
    double? windowHeight,
    double? windowX,
    double? windowY,
    @Default(false) bool windowMaximized,
  }) = _AppSettings;
}

/// Id of the single settings document. `0` is a valid explicit Isar id
/// (the auto-increment sentinel is i64 min), so this row round-trips fine.
const int kSettingsId = 0;

@collection
class IsarAppSettings {
  IsarAppSettings() : id = kSettingsId;

  /// Always [kSettingsId] for the single settings document.
  Id id;

  @enumerated
  ThemeMode themeMode = ThemeMode.system;

  @enumerated
  AudioPreset audioPreset = AudioPreset.flat;

  List<String> libraryPaths = [];
  bool skipSilence = false;
  bool loudnessNormalization = false;
  bool dynamicNormalization = false;
  bool voiceClarity = false;
  bool monoAudio = false;
  String audioDevice = 'auto';

  @enumerated
  PlayerThemeMode playerThemeMode = PlayerThemeMode.standard;

  bool showWaveform = true;
  bool showCoverReflection = true;
  int skipBackwardSeconds = 15;
  int skipForwardSeconds = 30;
  bool smartRewindEnabled = true;
  int smartRewindSeconds = 5;
  bool autoPlayNextInSeries = false;
  int dailyGoalMinutes = 30;
  double? windowWidth;
  double? windowHeight;
  double? windowX;
  double? windowY;
  bool windowMaximized = false;
}

@riverpod
class AppSettingsNotifier extends _$AppSettingsNotifier {
  late Isar _isar;

  @override
  AppSettings build() {
    _isar = ref.watch(isarProvider);
    final isarSettings = _isar.isarAppSettings.getSync(kSettingsId);
    if (isarSettings == null) {
      return const AppSettings();
    }

    return AppSettings(
      themeMode: isarSettings.themeMode,
      audioPreset: isarSettings.audioPreset,
      libraryPaths: isarSettings.libraryPaths,
      skipSilence: isarSettings.skipSilence,
      loudnessNormalization: isarSettings.loudnessNormalization,
      dynamicNormalization: isarSettings.dynamicNormalization,
      voiceClarity: isarSettings.voiceClarity,
      monoAudio: isarSettings.monoAudio,
      audioDevice: isarSettings.audioDevice,
      playerThemeMode: isarSettings.playerThemeMode,
      showWaveform: isarSettings.showWaveform,
      showCoverReflection: isarSettings.showCoverReflection,
      skipBackwardSeconds: isarSettings.skipBackwardSeconds,
      skipForwardSeconds: isarSettings.skipForwardSeconds,
      smartRewindEnabled: isarSettings.smartRewindEnabled,
      smartRewindSeconds: isarSettings.smartRewindSeconds,
      autoPlayNextInSeries: isarSettings.autoPlayNextInSeries,
      dailyGoalMinutes: isarSettings.dailyGoalMinutes,
      windowWidth: isarSettings.windowWidth,
      windowHeight: isarSettings.windowHeight,
      windowX: isarSettings.windowX,
      windowY: isarSettings.windowY,
      windowMaximized: isarSettings.windowMaximized,
    );
  }

  void _updateIsar(void Function(IsarAppSettings) update) {
    unawaited(
      _isar.writeTxn(() async {
        final settings =
            await _isar.isarAppSettings.get(kSettingsId) ?? IsarAppSettings();
        update(settings);
        await _isar.isarAppSettings.put(settings);
      }),
    );
  }

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    _updateIsar((s) => s.themeMode = mode);
  }

  void setAudioPreset(AudioPreset preset) {
    state = state.copyWith(audioPreset: preset);
    _updateIsar((s) => s.audioPreset = preset);

    // Apply filter immediately
    ref.read(mediaServiceProvider).setAudioFilter(preset.filter);
  }

  void setSkipSilence(bool enabled) {
    state = state.copyWith(skipSilence: enabled);
    _updateIsar((s) => s.skipSilence = enabled);
    ref.read(mediaServiceProvider).setSkipSilence(enabled);
  }

  void setLoudnessNormalization(bool enabled) {
    state = state.copyWith(loudnessNormalization: enabled);
    _updateIsar((s) => s.loudnessNormalization = enabled);
    ref.read(mediaServiceProvider).setLoudnessNormalization(enabled);
  }

  void setDynamicNormalization(bool enabled) {
    state = state.copyWith(dynamicNormalization: enabled);
    _updateIsar((s) => s.dynamicNormalization = enabled);
    ref.read(mediaServiceProvider).setDynamicNormalization(enabled);
  }

  void setVoiceClarity(bool enabled) {
    state = state.copyWith(voiceClarity: enabled);
    _updateIsar((s) => s.voiceClarity = enabled);
    ref.read(mediaServiceProvider).setVoiceClarity(enabled);
  }

  void setMonoAudio(bool enabled) {
    state = state.copyWith(monoAudio: enabled);
    _updateIsar((s) => s.monoAudio = enabled);
    ref.read(mediaServiceProvider).setMonoAudio(enabled);
  }

  void setAudioDevice(String device) {
    state = state.copyWith(audioDevice: device);
    _updateIsar((s) => s.audioDevice = device);
    ref.read(mediaServiceProvider).setAudioDevice(device);
  }

  void addLibraryPath(String path) {
    if (!state.libraryPaths.contains(path)) {
      final newPaths = [...state.libraryPaths, path];
      state = state.copyWith(libraryPaths: newPaths);
      _updateIsar((s) => s.libraryPaths = newPaths);
    }
  }

  void removeLibraryPath(String path) {
    final newPaths = state.libraryPaths.where((p) => p != path).toList();
    state = state.copyWith(libraryPaths: newPaths);
    _updateIsar((s) => s.libraryPaths = newPaths);
  }

  void setPlayerThemeMode(PlayerThemeMode mode) {
    state = state.copyWith(playerThemeMode: mode);
    _updateIsar((s) => s.playerThemeMode = mode);
  }

  void setShowWaveform(bool enabled) {
    state = state.copyWith(showWaveform: enabled);
    _updateIsar((s) => s.showWaveform = enabled);
  }

  void setShowCoverReflection(bool enabled) {
    state = state.copyWith(showCoverReflection: enabled);
    _updateIsar((s) => s.showCoverReflection = enabled);
  }

  void setSkipBackwardSeconds(int seconds) {
    final clamped = seconds.clamp(5, 120);
    state = state.copyWith(skipBackwardSeconds: clamped);
    _updateIsar((s) => s.skipBackwardSeconds = clamped);
  }

  void setSkipForwardSeconds(int seconds) {
    final clamped = seconds.clamp(5, 120);
    state = state.copyWith(skipForwardSeconds: clamped);
    _updateIsar((s) => s.skipForwardSeconds = clamped);
  }

  void setSmartRewindEnabled(bool enabled) {
    state = state.copyWith(smartRewindEnabled: enabled);
    _updateIsar((s) => s.smartRewindEnabled = enabled);
  }

  void setSmartRewindSeconds(int seconds) {
    final clamped = seconds.clamp(1, 30);
    state = state.copyWith(smartRewindSeconds: clamped);
    _updateIsar((s) => s.smartRewindSeconds = clamped);
  }

  void setAutoPlayNextInSeries(bool enabled) {
    state = state.copyWith(autoPlayNextInSeries: enabled);
    _updateIsar((s) => s.autoPlayNextInSeries = enabled);
  }

  void setDailyGoalMinutes(int minutes) {
    final clamped = minutes.clamp(5, 480);
    state = state.copyWith(dailyGoalMinutes: clamped);
    _updateIsar((s) => s.dailyGoalMinutes = clamped);
  }

  void setWindowBounds({
    double? width,
    double? height,
    double? x,
    double? y,
    bool? maximized,
  }) {
    state = state.copyWith(
      windowWidth: width ?? state.windowWidth,
      windowHeight: height ?? state.windowHeight,
      windowX: x ?? state.windowX,
      windowY: y ?? state.windowY,
      windowMaximized: maximized ?? state.windowMaximized,
    );
    _updateIsar((s) {
      if (width != null) s.windowWidth = width;
      if (height != null) s.windowHeight = height;
      if (x != null) s.windowX = x;
      if (y != null) s.windowY = y;
      if (maximized != null) s.windowMaximized = maximized;
    });
  }
}
