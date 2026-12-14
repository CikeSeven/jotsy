import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/log_recorder.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../diaries/models/diary_recording_state.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/delayed_loading_indicator.dart';
import '../../widgets/expressive_loading_indicator.dart';
import '../../widgets/form_width.dart';
import '../controllers/log_recording_controller.dart';
import '../widgets/settings_card_group.dart';

class LogRecordingPage extends StatefulWidget {
  const LogRecordingPage({super.key, this.recorder});

  final LogRecorder? recorder;

  @override
  State<LogRecordingPage> createState() => _LogRecordingPageState();
}

class _LogRecordingPageState extends State<LogRecordingPage> {
  late final _controller = LogRecordingController(
    widget.recorder ?? LogRecorder.instance,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppPageBackground(
      area: AppBackgroundArea.settings,
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: AppPageBackdrop.pageColorOf(context),
          appBar: AppTopBar(
            contentMaxWidth: FormWidth.maxWidth,
            title: Text(l10n.logRecordingTitle),
            leading: IconButton(
              tooltip: l10n.commonBack,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
            ),
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final side = FormWidth.extra(constraints.maxWidth);
              return ListenableBuilder(
                listenable: _controller,
                builder: (context, _) => ListView(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    12,
                    side,
                    24 + MediaQuery.viewPaddingOf(context).bottom,
                  ),
                  children: [
                    _Controls(recorder: _controller.recorder),
                    const SizedBox(height: 20),
                    _History(controller: _controller),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.recorder});

  final LogRecorder recorder;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final active = recorder.recording;
    final busy =
        recorder.phase == LogPhase.starting ||
        recorder.phase == LogPhase.saving;
    return SettingsCardGroup(
      footer: l10n.logRecordingPrivacy,
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.logRecordingInfo, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 16),
              if (active) ...[
                Text(l10n.logRecordingActive, textAlign: TextAlign.center),
                StreamBuilder(
                  stream: Stream.periodic(
                    const Duration(seconds: 1),
                    (_) => recorder.elapsed,
                  ),
                  builder: (context, _) => Text(
                    '${formatRecordingDuration(recorder.elapsed)} / ${formatRecordingDuration(LogRecorder.limit)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (recorder.phase == LogPhase.failed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    l10n.logRecordingFailed,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              if (busy)
                const Center(child: ExpressiveLoadingIndicator())
              else
                FilledButton.icon(
                  onPressed: active ? recorder.stop : recorder.start,
                  icon: FaIcon(
                    active ? FontAwesomeIcons.stop : FontAwesomeIcons.circle,
                    size: 14,
                  ),
                  label: Text(
                    active ? l10n.logRecordingStop : l10n.logRecordingStart,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.controller});

  final LogRecordingController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<List<RecordedLog>>(
      future: controller.history,
      builder: (context, snapshot) => SettingsCardGroup(
        title: l10n.logRecordingHistory,
        children: [
          if (snapshot.hasError)
            ListTile(
              title: Text(l10n.logRecordingFileError),
              trailing: TextButton(
                onPressed: controller.reload,
                child: Text(l10n.commonRetry),
              ),
            )
          else if (!snapshot.hasData)
            const Padding(
              padding: EdgeInsets.all(16),
              child: DelayedLoadingIndicator(),
            )
          else if (snapshot.data!.isEmpty)
            ListTile(title: Text(l10n.logRecordingEmpty))
          else
            for (final log in snapshot.data!)
              ListTile(
                title: Text(l10n.formatDateTimeMinute(log.started)),
                subtitle: Text('TXT · ${l10n.formatByteSize(log.bytes)}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: l10n.desktopSaveAs,
                      icon: const FaIcon(FontAwesomeIcons.download, size: 18),
                      onPressed: controller.busy
                          ? null
                          : () => controller.export(context, log),
                    ),
                    IconButton(
                      tooltip: l10n.commonDelete,
                      icon: const FaIcon(FontAwesomeIcons.trashCan, size: 18),
                      onPressed: controller.busy
                          ? null
                          : () => controller.delete(context, log),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
