import 'package:flutter_test/flutter_test.dart';
import 'package:file_manager/models/file_entry.dart';

void main() {
  test('file entry keeps its path, name and file metadata', () {
    final entry = FileEntry(
      path: '/storage/emulated/0/Download/report.pdf',
      name: 'report.pdf',
      isDirectory: false,
      size: 2048,
      modified: DateTime(2026, 12, 1),
    );

    expect(entry.name, 'report.pdf');
    expect(entry.isDirectory, isFalse);
    expect(entry.size, 2048);
  });
}
