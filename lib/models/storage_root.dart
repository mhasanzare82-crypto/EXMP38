class StorageRoot {
  const StorageRoot({
    required this.path,
    required this.label,
    required this.removable,
  });

  final String path;
  final String label;
  final bool removable;

  factory StorageRoot.fromMap(Map<Object?, Object?> map) {
    return StorageRoot(
      path: map['path'] as String,
      label: map['label'] as String,
      removable: map['removable'] as bool? ?? false,
    );
  }
}
