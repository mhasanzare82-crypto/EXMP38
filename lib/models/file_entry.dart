import 'package:path/path.dart' as p;

class FileEntry {
  const FileEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.size,
    required this.modified,
  });

  final String path;
  final String name;
  final bool isDirectory;
  final int size;
  final DateTime modified;

  factory FileEntry({
    required String path,
    required bool isDirectory,
    required int size,
    required DateTime modified,
  }) {
    return FileEntry(
      path: path,
      name: p.basename(path),
      isDirectory: isDirectory,
      size: size,
      modified: modified,
    );
  }
}
