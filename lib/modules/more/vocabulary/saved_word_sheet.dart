import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/widgets/note_sheet.dart';
import 'package:mangayomi/modules/lookup/lookup_card_parts.dart'
    show SavedSentence;
import 'package:mangayomi/modules/more/vocabulary/anki_send.dart';
import 'package:mangayomi/modules/more/vocabulary/saved_word_actions.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> showSavedWord(
  BuildContext context,
  WidgetRef ref,
  VocabularyWord opened, {
  required VoidCallback onDelete,
}) {
  final l10n = context.l10n;
  var w = opened;
  final voice = NovelTtsService.instance, waits = voice.waiting;
  final sheet = showShioriSheet<void>(
    context,
    builder: (_) => StatefulBuilder(
      builder: (sheet, redraw) {
        final theme = Theme.of(sheet);
        Future<void> edit({required bool note}) async {
          final edited = await editSavedWord(sheet, w, note: note);
          if (edited != null && sheet.mounted) redraw(() => w = edited);
        }

        return Padding(
          padding: const EdgeInsets.all(ShioriSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(w.word, style: theme.textTheme.headlineSmall),
                  ),
                  if (canSpeakSaved)
                    IconButton(
                      tooltip: l10n.book_lookup_speak,
                      icon: const Icon(Symbols.volume_up_rounded),
                      onPressed: () => speakSaved(sheet, ref, w),
                    ),
                ],
              ),
              if (w.reading case final r? when r.isNotEmpty)
                Text(r, style: TextStyle(color: context.shiori.color.fgMuted)),
              if (w.base case final b? when b.isNotEmpty)
                Text('→ $b', style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              InkWell(
                onTap: () => edit(note: false),
                child: w.meaning.isEmpty
                    ? Text(
                        l10n.book_lookup_saved_empty,
                        style: TextStyle(color: context.shiori.color.fgMuted),
                      )
                    : Text(w.meaning),
              ),
              if (w.note case final note? when note.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(l10n.book_note, style: theme.textTheme.labelMedium),
                SelectableText(note, onTap: () => edit(note: true)),
              ],
              if (w.sentence.isNotEmpty && w.sentence != w.word) ...[
                const SizedBox(height: 12),
                SavedSentence(w.sentence, w.word),
              ],
              if (w.bookTitle.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(w.bookTitle, style: theme.textTheme.bodySmall),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (isIOS || isDesktop)
                    ListenableBuilder(
                      listenable: Listenable.merge([ankiPreparing, ankiTaken]),
                      builder: (_, _) {
                        final now = vocabularyRepository.byId(w.id!) ?? w;
                        return ShioriButton.secondary(
                          icon: Symbols.style_rounded,
                          label: now.ankiSent == null
                              ? l10n.anki_add
                              : l10n.anki_added,
                          onPressed: ankiPreparing.value
                              ? null
                              : () => addToAnki(sheet, ref, now),
                        );
                      },
                    ),
                  if (w.note?.isEmpty ?? true)
                    ShioriButton.secondary(
                      icon: Symbols.edit_note_rounded,
                      label: l10n.book_note_hint,
                      onPressed: () => edit(note: true),
                    ),
                  if (w.link != null)
                    ShioriButton.secondary(
                      icon: Symbols.menu_book_rounded,
                      label: l10n.vocabulary_go_to_place,
                      onPressed: () {
                        Navigator.pop(sheet);
                        goToPlace(context, w);
                      },
                    ),
                  ShioriButton.secondary(
                    icon: Symbols.delete_rounded,
                    label: l10n.delete,
                    destructive: true,
                    onPressed: () {
                      Navigator.pop(sheet);
                      onDelete();
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
  return waits ? sheet : sheet.whenComplete(voice.goOn);
}

Future<VocabularyWord?> editSavedWord(
  BuildContext sheet,
  VocabularyWord w, {
  required bool note,
}) async {
  final old = note ? w.note ?? '' : w.meaning;
  final text = await editNote(
    sheet,
    text: w.word,
    note: old,
    color: sheet.shiori.color.fgMuted,
    hint: note ? null : '',
  );
  if (text == null || text == old) return null;
  final row = vocabularyRepository.find(w.word, w.sentence);
  if (row == null || row.id != w.id) return null;
  // Empty string, not null, sync keeps the old note on null
  note ? row.note = text : row.meaning = text;
  // A null dictionary counts as never looked up
  if (!note) row.dictionary ??= '';
  await vocabularyRepository.save(row);
  return row;
}
