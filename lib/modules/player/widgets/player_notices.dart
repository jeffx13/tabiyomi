import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/modules/player/mixins/anime_playback_failure_mixin.dart';
import 'package:mangayomi/models/skip_times.dart';
import 'package:mangayomi/modules/player/mixins/anime_stall_mixin.dart';
import 'package:mangayomi/modules/player/providers/auto_play_next_provider.dart';
import 'package:mangayomi/modules/player/utils/player_lock.dart';
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/modules/player/widgets/loading_note.dart';
import 'package:mangayomi/modules/player/widgets/over_video.dart';
import 'package:mangayomi/modules/player/widgets/playback_failure_card.dart';
import 'package:mangayomi/modules/player/widgets/player_overlay_surface.dart';
import 'package:mangayomi/modules/player/widgets/skip_pill.dart';
import 'package:mangayomi/modules/player/widgets/stall_card.dart';
import 'package:mangayomi/modules/player/widgets/up_next_card.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show Player;

class PlayerWaiting extends StatelessWidget {
  const PlayerWaiting({
    super.key,
    required this.player,
    required this.failure,
    required this.onBack,
    this.onServers,
  });

  final Player player;

  final ValueListenable<PlaybackFailure?> failure;
  final VoidCallback onBack;

  final VoidCallback? onServers;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black,
    child: Stack(
      children: [
        Positioned.fill(
          child: ValueListenableBuilder(
            valueListenable: failure,
            builder: (_, failed, _) => failed != null
                ? const SizedBox.shrink()
                : Stack(
                    children: [
                      const Center(child: PlayerBuffering()),
                      Positioned.fill(
                        child: LoadingNote(
                          shown: true,
                          player: player,
                          onServers: onServers,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              color: Colors.white,
              autofocus: isTv,
              icon: const BackButtonIcon(),
              onPressed: onBack,
            ),
          ),
        ),
      ],
    ),
  );
}

class SkipOfferPill extends riv.ConsumerWidget {
  const SkipOfferPill({
    super.key,
    required this.offer,
    required this.undo,
    required this.onSkip,
    required this.onUndo,
    required this.remoteBusy,
  });

  final ValueListenable<SkipSpan?> offer;
  final ValueNotifier<({SkipSpan span, Duration from})?> undo;
  final ValueChanged<SkipSpan> onSkip;
  final VoidCallback onUndo;

  final bool Function() remoteBusy;

  @override
  Widget build(BuildContext context, riv.WidgetRef ref) => ListenableBuilder(
    listenable: Listenable.merge([playerLocked, offer, undo]),
    builder: (context, _) {
      if (playerLocked.value) return const SizedBox.shrink();
      final l10n = context.l10n;
      final seconds = ref.read(aniSkipTimeoutLengthStateProvider);
      if (offer.value case final span?) {
        return OverVideo(
          key: ValueKey(span),
          busy: remoteBusy,
          child: SkipPill(
            label: switch (span.part) {
              SkipPart.opening => l10n.skip_opening,
              SkipPart.ending => l10n.skip_ending,
              SkipPart.recap => l10n.skip_recap,
            },
            seconds: seconds,
            onTap: () => onSkip(span),
          ),
        );
      }
      if (undo.value case final skip?) {
        final skipped = switch (skip.span.part) {
          SkipPart.opening => l10n.opening_skipped,
          SkipPart.ending => l10n.ending_skipped,
          SkipPart.recap => l10n.recap_skipped,
        };
        return OverVideo(
          key: ValueKey(skip),
          busy: remoteBusy,
          child: SkipPill(
            label: '$skipped · ${l10n.undo}',
            seconds: seconds,
            onTap: onUndo,
            onTimeout: () => undo.value = null,
          ),
        );
      }
      return const SizedBox.shrink();
    },
  );
}

class UpNextOffer extends riv.ConsumerWidget {
  const UpNextOffer({
    super.key,
    required this.stay,
    required this.endsIn,
    required this.goesOn,
    required this.onPlayNow,
    required this.onStay,
    required this.next,
    required this.remoteBusy,
    this.sound = false,
  });

  final bool sound;

  final bool Function() remoteBusy;

  final Listenable stay;
  final ValueListenable<int?> endsIn;
  final bool Function() goesOn;
  final VoidCallback onPlayNow;
  final VoidCallback onStay;

  final Chapter Function() next;

  @override
  Widget build(BuildContext context, riv.WidgetRef ref) {
    ref.watch(autoPlayNextOf(sound: sound));
    return ListenableBuilder(
      listenable: Listenable.merge([playerLocked, stay, playerSleep]),
      builder: (context, _) => playerLocked.value || !goesOn()
          ? const SizedBox.shrink()
          : ValueListenableBuilder<int?>(
              valueListenable: endsIn,
              builder: (context, seconds, _) => seconds == null
                  ? const SizedBox.shrink()
                  : OverVideo(
                      busy: remoteBusy,
                      child: riv.Consumer(
                        builder: (_, ref, _) => _card(ref, seconds),
                      ),
                    ),
            ),
    );
  }

  Widget _card(riv.WidgetRef ref, int seconds) {
    final chapter = next();
    final manga = chapter.manga.value!;
    final web = ref.episodeDetail(manga, chapter);
    final (:url, :wide) = episodePicture(chapter, manga, web);
    return Builder(
      builder: (context) => UpNextCard(
        sound: sound,
        secondsLeft: seconds,
        name: chapterDisplayName(
          chapter,
          manga,
          context.l10n,
          byNumber: ref.read(chapterNumberDisplayProvider).contains(manga.id),
          web: web,
        ),
        picture: url == null || url == manga.imageUrl
            ? null
            : wide
            ? coverProvider(url)
            : sourcePicture(url, manga, ref),
        blurred:
            !(chapter.isRead ?? false) &&
            ref.watch(blurUnwatchedPicturesStateProvider),
        onPlayNow: onPlayNow,
        onCancel: onStay,
      ),
    );
  }
}

class PlaybackFailureNotice extends StatelessWidget {
  const PlaybackFailureNotice({
    super.key,
    required this.failure,
    required this.offline,
    this.source,
    this.onOtherSources,
  });

  final ValueListenable<PlaybackFailure?> failure;
  final ValueListenable<bool> offline;
  final String? source;

  final VoidCallback? onOtherSources;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([failure, offline]),
    builder: (_, _) => switch (failure.value) {
      null => const SizedBox.shrink(),
      final failed => PlaybackFailureCard(
        failure: failed,
        offline: offline.value,
        source: source,
        onOtherSources: onOtherSources,
      ),
    },
  );
}

class PlaybackStallNotice extends StatelessWidget {
  const PlaybackStallNotice({
    super.key,
    required this.stall,
    required this.offline,
    required this.failure,
    this.onOtherSources,
  });

  final VoidCallback? onOtherSources;
  final ValueListenable<Stall?> stall;
  final ValueListenable<bool> offline;
  final ValueListenable<PlaybackFailure?> failure;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([stall, offline, failure, playerLocked]),
    builder: (_, _) => switch (stall.value) {
      _ when playerLocked.value => const SizedBox.shrink(),
      _ when offline.value && failure.value == null => const OfflineNotice(),
      final stall? => StallNotice(stall: stall, onOtherSources: onOtherSources),
      _ => const SizedBox.shrink(),
    },
  );
}
