import 'dart:async';

import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/services/book_voice/heard_text.dart';
import 'package:mangayomi/services/book_voice/listening.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

final Listenable listenChanges = Listenable.merge([
  BookVoice.instance,
  BookListening.instance,
]);

String listenWords(AppLocalizations l10n, int title) {
  final listening = BookListening.instance;
  final percent = (listening.done(title) * 100).floor();
  if (listening.title == title) {
    return switch (listening.model) {
      final part? => l10n.sound_listen_model((part * 100).floor()),
      null => l10n.sound_listening(percent),
    };
  }
  return switch (listening.fault(title)) {
    ListenFault.system => l10n.sound_listen_system,
    ListenFault.language => l10n.sound_listen_language,
    ListenFault.model => l10n.sound_listen_model_failed,
    ListenFault.sound || ListenFault.stopped => l10n.sound_listen_sound,
    ListenFault.nothing => l10n.sound_listen_download,
    null => l10n.sound_listened(percent),
  };
}

bool mayListen(int title) => !const {
  ListenFault.system,
  ListenFault.language,
}.contains(BookListening.instance.fault(title));

void listenOn(Chapter file, Duration place) =>
    unawaited(BookListening.instance.start(file, place: place, byPerson: true));

class ListenLine extends StatelessWidget {
  const ListenLine({super.key, required this.file, required this.place});

  final Chapter file;
  final Duration Function() place;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: listenChanges,
    builder: (context, _) {
      final title = file.mangaId!;
      final running = BookListening.instance.title == title;
      return Padding(
        padding: const EdgeInsetsDirectional.only(
          start: ShioriSpace.s24,
          end: ShioriSpace.s8,
        ),
        child: Row(
          spacing: ShioriSpace.s8,
          children: [
            Expanded(
              child: Text(
                listenWords(context.l10n, title),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.shiori.text.meta.copyWith(
                  color: Colors.white.withValues(alpha: Alphas.secondary),
                ),
              ),
            ),
            if (running || mayListen(title))
              IconButton(
                tooltip: running
                    ? context.l10n.sound_listen_stop
                    : context.l10n.sound_listen_go_on,
                color: Colors.white,
                icon: Icon(
                  running
                      ? Symbols.stop_circle_rounded
                      : Symbols.play_circle_rounded,
                ),
                onPressed: running
                    ? BookListening.instance.stop
                    : () => listenOn(file, place()),
              ),
          ],
        ),
      );
    },
  );
}
