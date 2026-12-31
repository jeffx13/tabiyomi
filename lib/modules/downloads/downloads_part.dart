import 'package:mangayomi/core/navigation/app_navigator.dart';

enum DownloadsPart { queue, kept }

void openDownloads(DownloadsPart part) =>
    AppNavigator.push('/downloadQueue', extra: part);
