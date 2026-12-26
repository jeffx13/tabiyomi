enum EpisodeEnd { brokeOff, next, seriesOver, stays }

EpisodeEnd episodeEnd({
  required bool ended,
  required bool hasNext,
  required bool goesOn,
  required bool completed,
  required bool tv,
}) {
  if (!ended) return EpisodeEnd.brokeOff;
  if (hasNext) return goesOn ? EpisodeEnd.next : EpisodeEnd.stays;
  return completed && !tv ? EpisodeEnd.seriesOver : EpisodeEnd.stays;
}
