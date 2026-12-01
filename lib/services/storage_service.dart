import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../models/file_entry.dart';
import '../models/storage_root.dart';

class StorageService {
  static const MethodChannel _channel = MethodChannel('file_manager/storage');

  Future<bool> hasStorageAccess() async {
    try {
      return await _channel.invokeMethod<bool>('hasAllFilesAccess') ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> requestStorageAccess() async {
    await _channel.invokeMethod<void>('requestAllFilesAccess');
  }

  Future<List<StorageRoot>> getStorageRoots() async {
    final values = await _channel.invokeListMethod<Object?>('getStorageRoots');
    return (values ?? const <Object?>[])
        .whereType<Map<Object?, Object?>>()
        .map(StorageRoot.fromMap)
        .toList();
  }

  Future<List<FileEntry>> listDirectory(String path) async {
    final directory = Directory(path);
    if (!await directory.exists()) {
      throw FileSystemException('پوشه در دسترس نیست', path);
    }

    final entities = await directory.list(followLinks: false).toList();
    final entries = <FileEntry>[];
    for (final entity in entities) {
      if (entity is Link) continue;
      try {
        final stat = await entity.stat();
        final isDirectory = stat.type == FileSystemEntityType.directory;
        if (!isDirectory && stat.type != FileSystemEntityType.file) continue;
        entries.add(FileEntry(
          path: entity.path,
          isDirectory: isDirectory,
          size: isDirectory ? 0 : stat.size,
          modified: stat.modified,
        ));
      } on FileSystemException {
        // Ignore inaccessible individual entries; keep the rest of the folder usable.
      }
    }
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  Future<FileEntry?> entryForPath(String path) async {
    try {
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.directory) {
        return null;
      }
      final stat = await FileStat.stat(path);
      return FileEntry(
        path: path,
        isDirectory: type == FileSystemEntityType.directory,
        size: type == FileSystemEntityType.file ? stat.size : 0,
        modified: stat.modified,
      );
    } on FileSystemException {
      return null;
    }
  }

  Future<void> deletePath(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type == FileSystemEntityType.file) {
      await File(path).delete();
    }
  }

  Future<String> renamePath(String source, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == '.' || trimmed == '..' ||
        trimmed.contains('/') || trimmed.contains(r'\\')) {
      throw const FileSystemException('نام فایل معتبر نیست');
    }
    final destination = p.join(p.dirname(source), trimmed);
    if (await FileSystemEntity.type(destination) != FileSystemEntityType.notFound) {
      throw const FileSystemException('فایلی با این نام از قبل وجود دارد');
    }
    final type = await FileSystemEntity.type(source, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(source).rename(destination);
    } else {
      await File(source).rename(destination);
    }
    return destination;
  }

  Future<Map<String, String>> copyOrMovePaths(
    List<String> sources,
    String destinationDirectory, {
    required bool move,
  }) async {
    final result = <String, String>{};
    for (final source in sources) {
      final type = await FileSystemEntity.type(source, followLinks: false);
      if (type == FileSystemEntityType.notFound) continue;
      if (type == FileSystemEntityType.directory &&
          (p.equals(destinationDirectory, source) ||
              p.isWithin(source, destinationDirectory))) {
        throw FileSystemException(
          'انتقال یا کپی پوشه به داخل خودش مجاز نیست',
          source,
        );
      }

      final target = await _availableDestination(
        p.join(destinationDirectory, p.basename(source)),
      );
      if (move) {
        try {
          if (type == FileSystemEntityType.directory) {
            await Directory(source).rename(target);
          } else {
            await File(source).rename(target);
          }
        } on FileSystemException {
          await _copyEntity(source, target, type);
          await _deleteEntity(source, type);
        }
      } else {
        await _copyEntity(source, target, type);
      }
      result[source] = target;
    }
    return result;
  }

  Future<String> _availableDestination(String proposed) async {
    if (await FileSystemEntity.type(proposed) == FileSystemEntityType.notFound) {
      return proposed;
    }
    final parent = p.dirname(proposed);
    final name = p.basenameWithoutExtension(proposed);
    final extension = p.extension(proposed);
    for (var index = 1; index < 10000; index++) {
      final candidate = p.join(parent, '$name ($index)$extension');
      if (await FileSystemEntity.type(candidate) == FileSystemEntityType.notFound) {
        return candidate;
      }
    }
    throw const FileSystemException('نام یکتایی برای فایل مقصد پیدا نشد');
  }

  Future<void> _copyEntity(
    String source,
    String destination,
    FileSystemEntityType type,
  ) async {
    if (type == FileSystemEntityType.directory) {
      final targetDirectory = Directory(destination);
      await targetDirectory.create(recursive: true);
      await for (final child in Directory(source).list(followLinks: false)) {
        if (child is Link) continue;
        final childType = await FileSystemEntity.type(child.path, followLinks: false);
        final childTarget = p.join(destination, p.basename(child.path));
        await _copyEntity(child.path, childTarget, childType);
      }
    } else if (type == FileSystemEntityType.file) {
      await Directory(p.dirname(destination)).create(recursive: true);
      await File(source).copy(destination);
    }
  }

  Future<void> _deleteEntity(String path, FileSystemEntityType type) async {
    if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type == FileSystemEntityType.file) {
      await File(path).delete();
    }
  }

  Future<bool> openFile(String path) async {
    try {
      return await _channel.invokeMethod<bool>('openFile', {'path': path}) ?? false;
    } on PlatformException {
      return false;
    }
  }

  String parentOf(String path) => p.dirname(path);
  bool isSameOrChild(String path, String parent) =>
      p.equals(path, parent) || p.isWithin(parent, path);
  String relativeTo(String path, String parent) => p.relative(path, from: parent);
}
