import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/models/v42_models.dart';
import '../../core/services/database_seeder.dart';
import '../../core/services/offline_sacred_repository.dart';
import '../../core/services/scripture_library.dart';
import '../../core/theme/glass_container.dart';
import '../../core/theme/story_share_sheet.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';

typedef Passage = ({int book, int chapter, int verse});

class BibleReader extends StatefulWidget {
  final String testament, query;
  final BibleVerseItem? target;
  const BibleReader(
      {super.key, required this.testament, required this.query, this.target});
  @override
  State<BibleReader> createState() => _BibleReaderState();
}

class _BibleReaderState extends State<BibleReader> {
  late final books = DatabaseService.kAllBibleBooks
      .where((b) => b.testament == widget.testament)
      .toList();
  late BibleBookMeta book = books.first;
  int chapter = 1;
  int? focus;
  bool original = false;
  Passage? bookmark;
  int generation = 0;
  List<BibleVerseItem>? items;
  final anchor = GlobalKey();
  String get _key => 'library.bookmark.${widget.testament}';

  @override
  void initState() {
    super.initState();
    final verse = widget.target;
    if (verse != null && books.any((b) => b.bookId == verse.bookId)) {
      book = books.firstWhere((b) => b.bookId == verse.bookId);
      chapter = verse.chapter;
      focus = verse.verse;
    }
    _load();
    _readBookmark();
  }

  Future<void> _readBookmark() async {
    try {
      final value = (await SharedPreferences.getInstance()).getStringList(_key);
      if (value == null || value.length != 3 || !mounted) return;
      final b = books.firstWhere((b) => b.bookId == int.tryParse(value.first));
      final c = int.parse(value[1]), v = int.parse(value[2]);
      if (c > 0 && c <= _count(b) && v > 0) {
        setState(() => bookmark = (book: b.bookId, chapter: c, verse: v));
      }
    } catch (e) {
      debugPrint('Bookmark: ${e.runtimeType}');
    }
  }

  Future<void> _save(int number) async {
    final next = (book: book.bookId, chapter: chapter, verse: number);
    final remove = next == bookmark;
    try {
      final prefs = await SharedPreferences.getInstance();
      final success = remove
          ? await prefs.remove(_key)
          : await prefs.setStringList(
              _key, ['${next.book}', '${next.chapter}', '$number']);
      if (!mounted) return;
      if (!success) throw const FormatException();
      setState(() => bookmark = remove ? null : next);
      if (!remove) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.placeSaved)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(context.l10n.couldNotCompleteThisActionTry)));
      }
    }
  }

  Future<void> _load() async {
    final request = ++generation;
    try {
      final rows =
          await ScriptureLibrary.chapter(book, chapter, original: original);
      if (mounted && generation == request) setState(() => items = rows);
    } catch (e) {
      debugPrint('Chapter: ${e.runtimeType}');
      if (mounted && generation == request) setState(() => items = []);
    }
  }

  void _open(BibleBookMeta next, int number,
      {int? verse, bool? originalLanguage}) {
    setState(() {
      book = next;
      focus = verse;
      items = null;
      original = originalLanguage ?? original;
      chapter = number.clamp(1, _count(next));
    });
    _load();
  }

  int _count(BibleBookMeta b) => ScriptureLibrary.chapterCount(b, original);
  void _turn(int delta) {
    int c = chapter + delta;
    final index = books.indexOf(book);
    if (c < 1) {
      final prev = books[index - 1];
      _open(prev, _count(prev));
    } else if (c > _count(book)) {
      _open(books[index + 1], 1);
    } else {
      _open(book, c);
    }
  }

  Future<void> _choose({bool chapterOnly = false}) async {
    final selected = chapterOnly
        ? book
        : await showModalBottomSheet<BibleBookMeta>(
            context: context,
            useSafeArea: true,
            isScrollControlled: true,
            builder: (c) => FractionallySizedBox(
                heightFactor: .78,
                child: ListView(children: [
                  for (final b in books)
                    ListTile(
                        selected: b == book,
                        title: Text(bookTitle(b)),
                        subtitle: Text(c.l10n.chapters(_count(b))),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(c, b))
                ])));
    if (selected == null || !mounted) return;
    final number = await showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        builder: (c) => Column(children: [
              Flexible(
                  flex: 0,
                  child: Text(
                      '${bookTitle(selected)}  ·  ${c.l10n.chooseChapter}',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis)),
              Expanded(
                  child: GridView.extent(
                      maxCrossAxisExtent: 84,
                      padding: const EdgeInsets.all(12),
                      children: [
                    for (int i = 1; i <= _count(selected); i++)
                      TextButton(
                          onPressed: () => Navigator.pop(c, i),
                          child: FittedBox(child: Text('$i')))
                  ]))
            ]));
    if (mounted && number != null) _open(selected, number);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final rows = items
            ?.where((v) =>
                widget.query.trim().isEmpty ||
                TurkishSearchNormalizer.matches(
                    '${v.bookName} ${v.chapter}:${v.verse} ${v.turkishText}',
                    widget.query))
            .toList() ??
        [];
    final start =
        rows.indexWhere((e) => e.verse == focus).clamp(0, rows.length);
    final saved = bookmark;
    final prev = chapter > 1 || book != books.first;
    final next = chapter < _count(book) || book != books.last;
    return CustomScrollView(
        key: ValueKey((generation, widget.query, items == null)),
        center: start > 0 ? anchor : null,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (start == 0) SliverToBoxAdapter(child: _header(saved)),
          if (start > 0)
            SliverList.builder(
                itemCount: start + 1,
                itemBuilder: (context, i) =>
                    i == start ? _header(saved) : _card(rows[start - 1 - i])),
          SliverList.builder(
              key: anchor,
              itemCount: rows.length - start,
              itemBuilder: (_, i) => _card(rows[start + i])),
          if (items == null)
            const SliverToBoxAdapter(child: LinearProgressIndicator())
          else if (items!.isEmpty)
            SliverToBoxAdapter(
                child: TextButton.icon(
                    onPressed: () => _open(book, chapter),
                    icon: const Icon(Icons.refresh),
                    label: Text('${t.contentUnavailable} ${t.retry}')))
          else if (rows.isEmpty)
            SliverToBoxAdapter(child: Text(t.noMatchesInSavedTexts)),
          SliverToBoxAdapter(
              child: Wrap(alignment: WrapAlignment.center, children: [
            TextButton.icon(
                onPressed: prev ? () => _turn(-1) : null,
                icon: const Icon(Icons.arrow_back),
                label: Text(t.previousChapter)),
            TextButton.icon(
                onPressed: () => _choose(),
                icon: const Icon(Icons.menu_book),
                label: Text(bookTitle(book))),
            TextButton.icon(
                onPressed: next ? () => _turn(1) : null,
                icon: const Icon(Icons.arrow_forward),
                label: Text(t.nextChapter))
          ]))
        ]);
  }

  Widget _header(Passage? saved) {
    final t = context.l10n;
    return GlassContainer(
        goldAccentBorder: true,
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(children: [
            IconButton(
                tooltip: t.previousChapter,
                onPressed:
                    chapter > 1 || book != books.first ? () => _turn(-1) : null,
                icon: const Icon(Icons.arrow_back)),
            Expanded(
                child: TextButton(
                    onPressed: () => _choose(),
                    child: Text(t.chapter(bookTitle(book), chapter),
                        textAlign: TextAlign.center))),
            IconButton(
                tooltip: t.nextChapter,
                onPressed: chapter < _count(book) || book != books.last
                    ? () => _turn(1)
                    : null,
                icon: const Icon(Icons.arrow_forward))
          ]),
          Wrap(alignment: WrapAlignment.center, children: [
            TextButton.icon(
                onPressed: () => _choose(chapterOnly: true),
                icon: const Icon(Icons.grid_view),
                label: Text(t.chooseChapter)),
            TextButton.icon(
                onPressed: () =>
                    _open(book, chapter, originalLanguage: !original),
                icon: const Icon(Icons.translate),
                label:
                    Text(original ? t.translatedEdition : t.originalEdition)),
            if (saved != null)
              TextButton.icon(
                  icon: const Icon(Icons.bookmark),
                  onPressed: () => _open(
                      DatabaseService.kAllBibleBooks[saved.book - 1],
                      saved.chapter,
                      verse: saved.verse,
                      originalLanguage: false),
                  label: Text(t.resumeAt(
                      '${bookTitle(DatabaseService.kAllBibleBooks[saved.book - 1])} ${saved.chapter}:${saved.verse}')))
          ]),
          Text(
              original
                  ? (book.bookId < 40
                      ? 'Westminster Leningrad Codex'
                      : 'Greek Majority Text')
                  : switch (t.localeName) {
                      'tr' =>
                        'YTC © 2023–2025 İsmail Serinken • eBible.org · CC BY-ND 4.0',
                      'en' => 'World English Bible · eBible.org',
                      _ => 'فان دايك · eBible.org'
                    },
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11))
        ]));
  }

  Widget _card(BibleVerseItem v) {
    final label = '${v.bookName} ${v.chapter}:${v.verse}';
    final active = !original &&
        bookmark == (book: v.bookId, chapter: v.chapter, verse: v.verse);
    return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: GlassContainer(
            goldAccentBorder: active || focus == v.verse,
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(label,
                            style: const TextStyle(
                                color: Color(0xffffd887),
                                fontWeight: FontWeight.w700))),
                    if (!original)
                      IconButton(
                          tooltip: context.l10n.savePlace,
                          onPressed: () => _save(v.verse),
                          icon: Icon(active
                              ? Icons.bookmark
                              : Icons.bookmark_outline)),
                    IconButton(
                        tooltip: context.l10n.share,
                        icon: const Icon(Icons.ios_share),
                        onPressed: () => StoryShareSheet.show(context,
                            turkishText: v.turkishText,
                            reference: label,
                            category: original ? 'original' : 'bible'))
                  ]),
                  SelectableText(v.turkishText,
                      textDirection: original
                          ? (v.bookId < 40
                              ? TextDirection.rtl
                              : TextDirection.ltr)
                          : null,
                      style: const TextStyle(fontSize: 17, height: 1.6))
                ])));
  }
}
