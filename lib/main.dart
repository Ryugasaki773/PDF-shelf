import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

void main() => runApp(const PdfShelfApp());

const wall = Color(0xFFEEF1EC);
const wood = Color(0xFF8A5A36);
const covers = [
  Color(0xFF7B2D3A), Color(0xFF1F4E5F), Color(0xFF2F5D3A),
  Color(0xFF5B3F7A), Color(0xFF8C5E15), Color(0xFF33415C),
];
const auto = '*auto*';

// Words in a file name that decide the shelf. Add your own here.
const subjects = {
  'Embryology': ['embryo', 'langman'],
  'Histology': ['histo', 'junqueira'],
  'Pathology': ['patho', 'robbins'],
  'Pharmacology': ['pharma', 'katzung'],
  'Microbiology': ['microbio'],
  'Biochemistry': ['biochem', 'harper'],
  'Physiology': ['physio', 'guyton', 'ganong'],
  'Anatomy': ['anatom', 'netter', 'chaurasia', 'snell', 'moore'],
};

String guessShelf(String name) {
  final n = name.toLowerCase();
  for (final entry in subjects.entries) {
    if (entry.value.any(n.contains)) return entry.key;
  }
  return 'Unsorted';
}

String baseName(String path) => path.split('/').last;

class PdfShelfApp extends StatelessWidget {
  const PdfShelfApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PDF Shelf',
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFF2F5D3A),
          scaffoldBackgroundColor: wall,
        ),
        home: const LibraryPage(),
      );
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  Directory? root;
  Map<String, List<File>> shelves = {};
  String query = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  // Each shelf is a folder and each book is a file inside it.
  Future<void> load() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/library');
    await dir.create(recursive: true);
    final found = <String, List<File>>{};
    final folders = dir.listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final folder in folders) {
      final books = folder.listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
      if (books.isNotEmpty) found[baseName(folder.path)] = books;
    }
    if (mounted) {
      setState(() {
        root = dir;
        shelves = found;
      });
    }
  }

  Future<String> freePath(String shelf, String name) async {
    final folder = await Directory('${root!.path}/$shelf').create(recursive: true);
    var target = '${folder.path}/$name';
    for (var i = 2; File(target).existsSync(); i++) {
      target = '${folder.path}/${i}_$name';
    }
    return target;
  }

  Future<String?> chooseShelf({bool allowAuto = false}) {
    var typed = '';
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Which shelf?'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (allowAuto)
              ListTile(
                title: const Text('Sort by file name'),
                onTap: () => Navigator.pop(context, auto),
              ),
            for (final name in shelves.keys)
              ListTile(title: Text(name), onTap: () => Navigator.pop(context, name)),
            TextField(
              decoration: const InputDecoration(labelText: 'New shelf name'),
              onChanged: (value) => typed = value,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final name = typed.replaceAll('/', '-').trim();
              if (name.isNotEmpty && name != '.' && name != '..') {
                Navigator.pop(context, name);
              }
            },
            child: const Text('Create shelf'),
          ),
        ],
      ),
    );
  }

  Future<void> addBooks() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (picked.isEmpty || !mounted) return;
    final choice = await chooseShelf(allowAuto: true);
    if (choice == null) return;
    for (final item in picked) {
      final String? source = item.path;
      if (source == null) continue;
      final shelf = choice == auto ? guessShelf(item.name) : choice;
      await File(source).copy(await freePath(shelf, item.name));
      // Delete only the picker's temporary copy, never your original.
      if (source.contains('/cache/')) await File(source).delete();
    }
    await load();
  }

  Future<void> openBook(File book) async {
    final result = await OpenFilex.open(book.path);
    if (result.type != ResultType.done && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open: ${result.message}')),
      );
    }
  }

  Future<void> bookMenu(File book, String shelf) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.drive_file_move),
            title: const Text('Move to another shelf'),
            onTap: () => Navigator.pop(context, 'move'),
          ),
          ListTile(
            leading: const Icon(Icons.delete),
            title: const Text('Remove from library'),
            onTap: () => Navigator.pop(context, 'remove'),
          ),
        ]),
      ),
    );
    if (!mounted) return;
    if (action == 'move') {
      final to = await chooseShelf();
      if (to != null && to != shelf) {
        await book.rename(await freePath(to, baseName(book.path)));
      }
    } else if (action == 'remove') {
      await book.delete();
    }
    await load();
  }

  Widget cover(File book, String shelf) {
    final title = baseName(book.path)
        .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
        .replaceAll('_', ' ');
    final sum = title.codeUnits.fold<int>(0, (a, b) => a + b);
    return GestureDetector(
      onTap: () => openBook(book),
      onLongPress: () => bookMenu(book, shelf),
      child: Container(
        width: 100,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: covers[sum % covers.length],
          border: const Border(left: BorderSide(color: Colors.black26, width: 6)),
        ),
        child: Text(
          title,
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget shelfRow(String name, List<File> books) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text('$name (${books.length})',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: books.length,
              separatorBuilder: (context, i) => const SizedBox(width: 8),
              itemBuilder: (context, i) => cover(books[i], name),
            ),
          ),
          Container(height: 12, color: wood),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    shelves.forEach((name, books) {
      final shown = books
          .where((b) => baseName(b.path).toLowerCase().contains(query.toLowerCase()))
          .toList();
      if (shown.isNotEmpty) rows.add(shelfRow(name, shown));
    });
    return Scaffold(
      appBar: AppBar(title: const Text('PDF Shelf'), backgroundColor: wall),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: root == null ? null : addBooks,
        icon: const Icon(Icons.add),
        label: const Text('Add books'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search your books',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => query = value),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    shelves.isEmpty
                        ? 'Your shelves are empty.\nTap "Add books" to start.'
                        : 'No book matches that search.',
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView(padding: const EdgeInsets.only(bottom: 96), children: rows),
        ),
      ]),
    );
  }
}
