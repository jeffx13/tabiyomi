import 'package:file_picker/file_picker.dart';

Future<String?> pickFolder({String? dialogTitle, String? initialDirectory}) =>
    // The replacement returns an Android URI that dart:io can't open
    // ignore: deprecated_member_use
    FilePicker.getDirectoryPath(
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
