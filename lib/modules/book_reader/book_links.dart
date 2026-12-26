bool opensOutsideApp(Uri uri) =>
    const {'http', 'https', 'mailto'}.contains(uri.scheme.toLowerCase());
