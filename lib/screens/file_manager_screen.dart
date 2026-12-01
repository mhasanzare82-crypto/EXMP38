import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/file_entry.dart';
import '../models/storage_root.dart';
import '../services/preferences_service.dart';
import '../services/storage_service.dart';

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({super.key});
  @override
  State<FileManagerScreen> createState() => _FileManagerScreenState();
}

class _FileManagerScreenState extends State<FileManagerScreen> with WidgetsBindingObserver {
  final _storage = StorageService();
  final _prefs = PreferencesService();
  final _search = TextEditingController();
  bool _loading = true, _access = false, _searching = false, _selecting = false;
  bool _pendingMove = false, _newest = false, _largest = false;
  List<StorageRoot> _roots = [];
  String? _root, _current;
  List<FileEntry> _entries = [], _pinsEntries = [], _recentEntries = [];
  List<String> _pins = [], _recent = [], _pending = [];
  final Set<String> _selected = {};
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshAccess();
  }

  Future<void> _init() async {
    _pins = await _prefs.loadPins();
    _recent = await _prefs.loadRecent();
    await _refreshAccess();
  }

  Future<void> _refreshAccess() async {
    final allowed = await _storage.hasStorageAccess();
    if (!mounted) return;
    if (!allowed) {
      setState(() { _access = false; _loading = false; _roots = []; _entries = []; });
      return;
    }
    try {
      final roots = await _storage.getStorageRoots();
      if (!mounted) return;
      setState(() {
        _access = true;
        _roots = roots;
        _loading = false;
        if (_root == null || !roots.any((r) => r.path == _root)) {
          _root = roots.isEmpty ? null : roots.first.path;
          _current = _root;
        }
      });
      if (_current != null) await _refreshEntries();
      await _refreshSavedEntries();
    } catch (e) {
      if (mounted) { setState(() => _loading = false); _message('خطا در شناسایی حافظه: $e'); }
    }
  }

  Future<void> _requestAccess() async {
    try {
      await _storage.requestStorageAccess();
      _message('دسترسی را در تنظیمات فعال کنید و به برنامه برگردید.');
    } catch (e) { _message('بازکردن تنظیمات ناموفق بود: $e'); }
  }

  Future<void> _refreshEntries() async {
    final path = _current;
    if (path == null) return;
    try {
      final list = await _storage.listDirectory(path);
      if (mounted) setState(() { _entries = list; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() { _entries = []; _loading = false; }); _message('خواندن پوشه ناموفق بود: $e'); }
    }
  }

  Future<void> _refreshSavedEntries() async {
    final pins = <FileEntry>[], recent = <FileEntry>[];
    for (final path in _pins) {
      final entry = await _storage.entryForPath(path);
      if (entry != null) pins.add(entry);
    }
    for (final path in _recent) {
      final entry = await _storage.entryForPath(path);
      if (entry != null) recent.add(entry);
    }
    if (mounted) setState(() { _pinsEntries = pins; _recentEntries = recent; });
  }

  List<FileEntry> get _visible {
    final q = _query.trim().toLowerCase();
    final list = _entries.where((e) => q.isEmpty || e.name.toLowerCase().contains(q)).toList();
    list.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      if (_newest) return b.modified.compareTo(a.modified);
      if (_largest && !a.isDirectory) return b.size.compareTo(a.size);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _changeRoot(String path) async {
    setState(() { _root = path; _current = path; _selected.clear(); _selecting = false; });
    await _refreshEntries();
  }

  Future<void> _navigate(String path) async {
    setState(() { _current = path; _selected.clear(); _selecting = false; });
    await _refreshEntries();
  }

  Future<void> _up() async {
    if (_current == null || _root == null || p.equals(_current!, _root!)) return;
    final parent = p.dirname(_current!);
    if (p.equals(parent, _current!) || (!p.isWithin(_root!, parent) && !p.equals(_root!, parent))) return;
    await _navigate(parent);
  }

  void _select(FileEntry entry) {
    setState(() {
      _selecting = true;
      if (!_selected.add(entry.path)) _selected.remove(entry.path);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  Future<void> _pin(String path) async {
    setState(() {
      if (_pins.contains(path)) { _pins.remove(path); } else { _pins.insert(0, path); }
    });
    await _prefs.savePins(_pins);
    await _refreshSavedEntries();
    _message(_pins.contains(path) ? 'به پین‌شده‌ها اضافه شد.' : 'از پین‌شده‌ها حذف شد.');
  }

  Future<void> _addRecent(String path) async {
    _recent.remove(path);
    _recent.insert(0, path);
    if (_recent.length > 30) _recent = _recent.take(30).toList();
    await _prefs.saveRecent(_recent);
    await _refreshSavedEntries();
  }

  Future<void> _open(FileEntry entry) async {
    if (entry.isDirectory) { await _navigate(entry.path); return; }
    await _addRecent(entry.path);
    if (!await _storage.openFile(entry.path)) _message('برنامه‌ای برای بازکردن این نوع فایل پیدا نشد.');
  }

  Future<void> _prepareTransfer(bool move) async {
    if (_selected.isEmpty) return;
    setState(() {
      _pending = _selected.toList();
      _pendingMove = move;
      _selected.clear();
      _selecting = false;
    });
    _message('پوشه مقصد را باز کنید و دکمه پایین صفحه را بزنید.');
  }

  List<String> _remap(List<String> values, Map<String, String> changes) {
    return values.map((value) {
      for (final item in changes.entries) {
        if (p.equals(value, item.key)) return item.value;
        if (p.isWithin(item.key, value)) return p.join(item.value, p.relative(value, from: item.key));
      }
      return value;
    }).toList();
  }

  Future<void> _paste() async {
    if (_current == null || _pending.isEmpty) return;
    try {
      final moved = await _storage.copyOrMovePaths(_pending, _current!, move: _pendingMove);
      if (_pendingMove) {
        _pins = _remap(_pins, moved);
        _recent = _remap(_recent, moved);
        await _prefs.savePins(_pins);
        await _prefs.saveRecent(_recent);
      }
      setState(() => _pending = []);
      await _refreshEntries();
      await _refreshSavedEntries();
      _message(_pendingMove ? 'انتقال انجام شد.' : 'کپی انجام شد.');
    } catch (e) { _message('عملیات انجام نشد: $e'); }
  }

  Future<bool> _confirm(String title, String body) async {
    return await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title), content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأیید')),
        ],
      ),
    ) ?? false;
  }

  Future<void> _deletePaths(List<String> paths) async {
    if (paths.isEmpty) return;
    if (!await _confirm('حذف موارد', 'آیا از حذف موارد انتخاب‌شده مطمئن هستید؟')) return;
    try {
      for (final path in paths) { await _storage.deletePath(path); }
      _pins.removeWhere((value) => paths.any((path) => p.equals(value, path) || p.isWithin(path, value)));
      _recent.removeWhere((value) => paths.any((path) => p.equals(value, path) || p.isWithin(path, value)));
      await _prefs.savePins(_pins);
      await _prefs.saveRecent(_recent);
      setState(() { _selected.clear(); _selecting = false; });
      await _refreshEntries();
      await _refreshSavedEntries();
      _message('حذف انجام شد.');
    } catch (e) { _message('حذف کامل نشد: $e'); await _refreshEntries(); }
  }

  Future<void> _rename(FileEntry entry) async {
    final controller = TextEditingController(text: entry.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تغییر نام'),
        content: TextField(controller: controller, autofocus: true, textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'نام جدید'),
          onSubmitted: (v) => Navigator.pop(context, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('ذخیره')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || name.trim() == entry.name) return;
    try {
      final target = await _storage.renamePath(entry.path, name);
      _pins = _remap(_pins, {entry.path: target});
      _recent = _remap(_recent, {entry.path: target});
      await _prefs.savePins(_pins);
      await _prefs.saveRecent(_recent);
      await _refreshEntries();
      await _refreshSavedEntries();
      _message('نام تغییر کرد.');
    } catch (e) { _message('تغییر نام انجام نشد: $e'); }
  }

  void _entryMenu(FileEntry entry) {
    showModalBottomSheet<void>(
      context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: Wrap(children: [
        ListTile(
          leading: const Icon(Icons.push_pin_outlined),
          title: Text(_pins.contains(entry.path) ? 'برداشتن پین' : 'پین در بالای صفحه'),
          onTap: () { Navigator.pop(sheet); _pin(entry.path); },
        ),
        ListTile(
          leading: const Icon(Icons.drive_file_rename_outline), title: const Text('تغییر نام'),
          onTap: () { Navigator.pop(sheet); _rename(entry); },
        ),
        ListTile(
          leading: const Icon(Icons.delete_outline, color: Colors.red), title: const Text('حذف'),
          onTap: () { Navigator.pop(sheet); _deletePaths([entry.path]); },
        ),
        ListTile(
          leading: const Icon(Icons.check_circle_outline), title: const Text('انتخاب'),
          onTap: () { Navigator.pop(sheet); _select(entry); },
        ),
      ])),
    );
  }

  Future<void> _showRecent() async {
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheet).size.height * .65,
          child: Column(children: [
            const Padding(padding: EdgeInsets.all(14), child: Text('فایل‌های اخیر', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
            Expanded(child: _recentEntries.isEmpty
              ? const Center(child: Text('هنوز فایلی باز نشده است.'))
              : ListView(children: _recentEntries.map((entry) => ListTile(
                  leading: Icon(entry.isDirectory ? Icons.folder : _fileIcon(entry.name)),
                  title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(entry.path, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr),
                  onTap: () { Navigator.pop(sheet); _open(entry); },
                )).toList())),
          ]),
        ),
      ),
    );
  }

  void _toggleSearch() {
    setState(() { _searching = !_searching; _query = ''; _search.clear(); });
  }

  String _size(int value) {
    if (value < 1024) return '$value بایت';
    if (value < 1048576) return '${(value / 1024).toStringAsFixed(1)} کیلوبایت';
    if (value < 1073741824) return '${(value / 1048576).toStringAsFixed(1)} مگابایت';
    return '${(value / 1073741824).toStringAsFixed(2)} گیگابایت';
  }

  String _date(DateTime value) {
    final d = value.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)}';
  }

  IconData _fileIcon(String name) {
    final ext = p.extension(name).toLowerCase();
    if (['.jpg', '.jpeg', '.png', '.gif', '.webp', '.heic'].contains(ext)) return Icons.image_outlined;
    if (['.mp3', '.wav', '.m4a', '.aac', '.flac', '.ogg'].contains(ext)) return Icons.audio_file_outlined;
    if (['.mp4', '.mkv', '.mov', '.avi', '.webm'].contains(ext)) return Icons.video_file_outlined;
    if (ext == '.pdf') return Icons.picture_as_pdf_outlined;
    if (['.zip', '.rar', '.7z', '.tar', '.gz'].contains(ext)) return Icons.folder_zip_outlined;
    if (['.doc', '.docx', '.txt', '.rtf'].contains(ext)) return Icons.description_outlined;
    return Icons.insert_drive_file_outlined;
  }

  Widget _pinnedSection() {
    if (_pinsEntries.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.push_pin, size: 17), const SizedBox(width: 6),
          const Text('پین‌شده‌ها', style: TextStyle(fontWeight: FontWeight.w700)),
          const Spacer(), Text('${_pinsEntries.length} مورد', style: Theme.of(context).textTheme.labelSmall),
        ]),
        const SizedBox(height: 8),
        SizedBox(height: 72, child: ListView.separated(
          scrollDirection: Axis.horizontal, itemCount: _pinsEntries.length,
          separatorBuilder: (context, index) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final entry = _pinsEntries[index];
            return Material(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _open(entry), onLongPress: () => _entryMenu(entry),
                child: SizedBox(width: 145, child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(children: [
                    Icon(entry.isDirectory ? Icons.folder : _fileIcon(entry.name),
                      color: entry.isDirectory ? Colors.amber.shade800 : Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                  ]),
                )),
              ),
            );
          },
        )),
        const Divider(height: 16),
      ]),
    );
  }

  Widget _row(FileEntry entry) {
    final selected = _selected.contains(entry.path);
    return Material(
      color: selected ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: .55) : Colors.transparent,
      child: ListTile(
        dense: true, minVerticalPadding: 8,
        leading: Icon(entry.isDirectory ? Icons.folder_rounded : _fileIcon(entry.name), size: 27,
          color: entry.isDirectory ? Colors.amber.shade800 : Theme.of(context).colorScheme.primary),
        title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: Text(entry.isDirectory ? 'پوشه  •  ${_date(entry.modified)}' : '${_size(entry.size)}  •  ${_date(entry.modified)}',
          maxLines: 1, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.black54)),
        trailing: _selecting
          ? Checkbox(value: selected, onChanged: (_) => _select(entry), visualDensity: VisualDensity.compact)
          : IconButton(icon: const Icon(Icons.more_vert), tooltip: 'عملیات بیشتر', onPressed: () => _entryMenu(entry)),
        onTap: () => _selecting ? _select(entry) : _open(entry),
        onLongPress: () => _select(entry),
      ),
    );
  }

  Widget _permissionPage() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.folder_open_rounded, size: 76, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 18),
        const Text('برای مدیریت فایل‌ها به دسترسی حافظه نیاز داریم',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        const Text('با فعال‌کردن دسترسی مدیریت همه فایل‌ها می‌توانید پوشه‌ها را مرور کنید و فایل‌ها را کپی، منتقل یا حذف کنید.',
          textAlign: TextAlign.center),
        const SizedBox(height: 22),
        FilledButton.icon(onPressed: _requestAccess, icon: const Icon(Icons.lock_open),
          label: const Text('فعال‌کردن دسترسی حافظه')),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final current = _current, root = _root;
    final canGoUp = current != null && root != null && !p.equals(current, root);
    return PopScope(
      canPop: !canGoUp,
      onPopInvokedWithResult: (didPop, result) { if (!didPop && canGoUp) _up(); },
      child: Scaffold(
        appBar: AppBar(
          leading: canGoUp ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: _up)
            : const Padding(padding: EdgeInsets.all(13), child: Icon(Icons.folder_copy_outlined)),
          title: _searching
            ? TextField(controller: _search, autofocus: true, decoration: const InputDecoration(
                hintText: 'جست‌وجو در این پوشه', border: InputBorder.none),
                onChanged: (v) => setState(() => _query = v))
            : const Text('مدیریت فایل', style: TextStyle(fontWeight: FontWeight.w700)),
          actions: [
            IconButton(tooltip: 'جست‌وجو', onPressed: _toggleSearch, icon: Icon(_searching ? Icons.close : Icons.search)),
            IconButton(tooltip: 'فایل‌های اخیر', onPressed: _showRecent, icon: const Icon(Icons.history)),
            PopupMenuButton<String>(
              tooltip: 'مرتب‌سازی',
              onSelected: (v) => setState(() { _newest = v == 'newest'; _largest = v == 'largest'; }),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'name', child: Text('مرتب‌سازی بر اساس نام')),
                PopupMenuItem(value: 'newest', child: Text('جدیدترین ابتدا')),
                PopupMenuItem(value: 'largest', child: Text('بزرگ‌ترین ابتدا')),
              ], icon: const Icon(Icons.sort)),
            IconButton(tooltip: 'بازخوانی', onPressed: _refreshAccess, icon: const Icon(Icons.refresh)),
          ],
        ),
        body: !_access
          ? (_loading ? const Center(child: CircularProgressIndicator()) : _permissionPage())
          : Column(children: [
              if (_roots.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                  child: Row(children: [
                    const Icon(Icons.storage_outlined, size: 20), const SizedBox(width: 8),
                    Expanded(child: DropdownButtonHideUnderline(child: DropdownButton<String>(
                      value: _roots.any((r) => r.path == _root) ? _root : null,
                      isExpanded: true, hint: const Text('انتخاب حافظه'),
                      items: _roots.map((r) => DropdownMenuItem(value: r.path, child: Text(r.label))).toList(),
                      onChanged: (v) { if (v != null) _changeRoot(v); },
                    ))),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: Text(
                      current == null ? '' : p.equals(current, root ?? '') ? '/' : p.relative(current, from: root ?? current),
                      maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr,
                      textAlign: TextAlign.end, style: Theme.of(context).textTheme.bodySmall)),
                  ]),
                ),
              _pinnedSection(),
              if (_pending.isNotEmpty)
                Material(color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Row(children: [
                      Expanded(child: Text('${_pending.length} مورد آماده ${_pendingMove ? 'انتقال' : 'کپی'}')),
                      TextButton(onPressed: () => setState(() => _pending = []), child: const Text('لغو')),
                      FilledButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste, size: 18),
                        label: Text(_pendingMove ? 'انتقال به اینجا' : 'کپی در اینجا')),
                    ]))),
              Expanded(child: _loading ? const Center(child: CircularProgressIndicator())
                : _visible.isEmpty ? Center(child: Text(_query.isEmpty ? 'این پوشه خالی است.' : 'فایلی پیدا نشد.'))
                : RefreshIndicator(onRefresh: _refreshEntries, child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(), itemCount: _visible.length,
                    separatorBuilder: (context, index) => const Divider(height: 1, indent: 54),
                    itemBuilder: (context, index) => _row(_visible[index])))),
            ]),
        bottomNavigationBar: _selecting
          ? SafeArea(child: Material(elevation: 8, color: Theme.of(context).colorScheme.surface,
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  Text('${_selected.length} انتخاب'),
                  IconButton(tooltip: 'کپی', onPressed: () => _prepareTransfer(false), icon: const Icon(Icons.copy_outlined)),
                  IconButton(tooltip: 'انتقال', onPressed: () => _prepareTransfer(true), icon: const Icon(Icons.drive_file_move_outline)),
                  IconButton(tooltip: 'حذف', onPressed: () => _deletePaths(_selected.toList()),
                    icon: const Icon(Icons.delete_outline, color: Colors.red)),
                  IconButton(tooltip: 'لغو انتخاب', onPressed: () => setState(() { _selected.clear(); _selecting = false; }),
                    icon: const Icon(Icons.close)),
                ]))))
          : null,
      ),
    );
  }
}
