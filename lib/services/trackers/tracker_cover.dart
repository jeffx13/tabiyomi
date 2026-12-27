String traktCoverUrl(Map media) {
  if (media['images'] case final Map images) {
    for (final kind in const ['poster', 'fanart']) {
      if (images[kind] case [final String url, ...]) {
        return url.startsWith('http') ? url : 'https://$url';
      }
    }
  }
  return '';
}

String simklFanartUrl(Object id) => 'https://simkl.in/fanart/${id}_medium.jpg';

String simklPosterUrl(Object id) => 'https://simkl.in/posters/${id}_m.webp';
