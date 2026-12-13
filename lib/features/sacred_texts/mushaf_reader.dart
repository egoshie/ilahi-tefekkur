import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/scripture_library.dart';
import '../../l10n/language.dart';

class MushafReader extends StatefulWidget {
  final int surah, verse;
  const MushafReader({super.key, required this.surah, this.verse = 1});
  @override
  State<MushafReader> createState() => _MushafReaderState();
}

enum _Paper {
  parchment(0xfff9efd8, 0xff312314, 0xff795222),
  night(0xff111722, 0xffede8db, 0xffedc684),
  emerald(0xff072c28, 0xffedf6ee, 0xffead1a0);

  final int bg, ink, detail;
  const _Paper(this.bg, this.ink, this.detail);
}

class _MushafReaderState extends State<MushafReader> {
  PageController? _controller;
  List<List<MushafVerse>> pages = [];
  int page = 1;
  bool rtl = true, meaning = false, failed = false;
  double size = 25;
  _Paper paper = _Paper.parchment;
  SharedPreferences? prefs;
  int? saved;
  static const mark = 'mushaf.lastPage';
  Color get ink => Color(paper.ink);
  Color get accent => Color(paper.detail);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await ScriptureLibrary.quran();
      final groups = List.generate(604, (_) => <MushafVerse>[]);
      for (final v in all) {
        groups[v.page - 1].add(v);
      }
      final start = all
          .firstWhere(
              (v) => v.surah == widget.surah && v.number == widget.verse,
              orElse: () => all.first)
          .page;
      try {
        prefs = await SharedPreferences.getInstance()
            .timeout(const Duration(seconds: 3));
        final pos = prefs?.getInt(mark);
        if (pos != null && pos >= 1 && pos <= 604) saved = pos;
        rtl = prefs?.getBool('mushaf.rtl') ?? true;
        size = (prefs?.getDouble('mushaf.size') ?? 25).clamp(18, 40);
        meaning = prefs?.getBool('mushaf.translation') ?? false;
        paper = _Paper.values[(prefs?.getInt('mushaf.paper') ?? 0).clamp(0, 2)];
      } catch (e) {
        debugPrint('Mushaf preferences: ${e.runtimeType}');
      }
      if (!mounted) return;
      setState(() {
        page = start;
        pages = groups;
        _controller = PageController(initialPage: start - 1, keepPage: false);
      });
    } catch (e) {
      debugPrint('Mushaf: ${e.runtimeType}');
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _jump(int value) {
    if (value < 1 || value > 604) return;
    if ((page - value).abs() == 1 && !MediaQuery.disableAnimationsOf(context)) {
      _controller!.animateToPage(value - 1,
          duration: const Duration(milliseconds: 370),
          curve: Curves.easeOutCubic);
    } else {
      _controller!.jumpToPage(value - 1);
    }
  }

  Future<void> _settings() async {
    await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (c) => StatefulBuilder(builder: (c, rebuild) {
              final t = c.l10n;
              void change(VoidCallback fn) {
                setState(fn);
                rebuild(() {});
              }

              return SafeArea(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(22),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(t.readerSettings,
                            style: Theme.of(c).textTheme.titleLarge),
                        const SizedBox(height: 14),
                        Wrap(spacing: 8, children: [
                          for (final tone in _Paper.values)
                            ChoiceChip(
                                avatar: CircleAvatar(
                                    backgroundColor: Color(tone.bg)),
                                label: Text([
                                  t.paper,
                                  t.nightInk,
                                  t.deepGreen
                                ][tone.index]),
                                selected: paper == tone,
                                onSelected: (_) => change(() => paper = tone))
                        ]),
                        Text('${t.fontSizeLabel} · ${size.round()}'),
                        Slider(
                            min: 18,
                            max: 40,
                            divisions: 22,
                            value: size,
                            onChanged: (v) => change(() => size = v)),
                        SwitchListTile.adaptive(
                            title: Text(t.translationOn),
                            value: meaning,
                            onChanged: (v) => change(() => meaning = v)),
                        SwitchListTile.adaptive(
                            title: Text(t.turnRtl),
                            value: rtl,
                            onChanged: (v) => change(() => rtl = v)),
                      ])));
            }));
    final store = prefs;
    if (store != null) {
      await Future.wait([
        store.setBool('mushaf.rtl', rtl),
        store.setDouble('mushaf.size', size),
        store.setInt('mushaf.paper', paper.index),
        store.setBool('mushaf.translation', meaning)
      ]);
    }
  }

  Future<void> _pick() async {
    final controller = ScrollController(initialScrollOffset: (page - 1) * 60.0);
    final result = await showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        builder: (c) => ListView.builder(
            controller: controller,
            itemCount: 604,
            itemExtent: 60,
            itemBuilder: (c, i) => Material(
                color: i == page - 1 ? Colors.white12 : Colors.transparent,
                child: InkWell(
                    onTap: () => Navigator.pop(c, i + 1),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(children: [
                          Expanded(
                              child: Text(
                                  '${c.l10n.pageN(i + 1)} · ${pages[i].first.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)),
                          Flexible(
                              child: Text(c.l10n.juzN(pages[i].first.juz),
                                  maxLines: 1, overflow: TextOverflow.ellipsis))
                        ]))))));
    controller.dispose();
    if (mounted && result != null) _jump(result);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final controller = _controller;
    return Scaffold(
        backgroundColor: Color(paper.bg),
        appBar: AppBar(
            foregroundColor: ink,
            backgroundColor: Color(paper.bg),
            title: Text(t.mushaf),
            actions: controller == null
                ? null
                : [
                    if (saved != null)
                      IconButton(
                          tooltip: t.resumeAt(t.pageN(saved!)),
                          icon: const Icon(Icons.bookmark),
                          onPressed: () => _jump(saved!)),
                    IconButton(
                        tooltip: t.readerSettings,
                        icon: const Icon(Icons.tune),
                        onPressed: _settings)
                  ]),
        body: SafeArea(
            child: failed
                ? Center(
                    child: TextButton(
                        onPressed: () {
                          setState(() => failed = false);
                          _load();
                        },
                        child: Text(t.retry)))
                : controller == null
                    ? const Center(child: CircularProgressIndicator())
                    : Column(children: [
                        if (saved != null &&
                            saved != page &&
                            MediaQuery.sizeOf(context).height > 460)
                          TextButton(
                              onPressed: () => _jump(saved!),
                              child: Text(t.resumeAt(t.pageN(saved!)),
                                  style: TextStyle(color: accent))),
                        Expanded(
                            child: Directionality(
                                textDirection:
                                    rtl ? TextDirection.rtl : TextDirection.ltr,
                                child: PageView.builder(
                                    key: const ValueKey('mushafPages'),
                                    controller: controller,
                                    itemCount: 604,
                                    onPageChanged: (i) {
                                      setState(() {
                                        page = i + 1;
                                        saved = page;
                                      });
                                      prefs?.setInt(mark, page);
                                    },
                                    itemBuilder: (c, i) => Directionality(
                                        textDirection:
                                            Directionality.of(context),
                                        child: _Leaf(
                                            controller: controller,
                                            index: i,
                                            rtl: rtl,
                                            child: _sheet(i)))))),
                        Row(
                            textDirection:
                                rtl ? TextDirection.rtl : TextDirection.ltr,
                            children: [
                              IconButton(
                                  color: accent,
                                  tooltip: t.previousPage,
                                  onPressed:
                                      page == 1 ? null : () => _jump(page - 1),
                                  icon: Icon(
                                      rtl
                                          ? Icons.chevron_right
                                          : Icons.chevron_left,
                                      textDirection: TextDirection.ltr)),
                              Expanded(
                                  child: TextButton(
                                      onPressed: _pick,
                                      child: Text('${t.pageN(page)} / 604',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: accent)))),
                              IconButton(
                                  color: accent,
                                  tooltip: t.nextLabel,
                                  onPressed: page == 604
                                      ? null
                                      : () => _jump(page + 1),
                                  icon: Icon(
                                      rtl
                                          ? Icons.chevron_left
                                          : Icons.chevron_right,
                                      textDirection: TextDirection.ltr)),
                            ])
                      ])));
  }

  Widget _sheet(int i) {
    final rows = pages[i], t = context.l10n;
    final spans = <Widget>[];
    for (final group in rows.map((v) => v.surah).toSet()) {
      final verses = rows.where((v) => v.surah == group);
      final first = verses.first;
      spans.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text('۞  ${first.title}  ۞',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: accent, fontSize: 19, fontWeight: FontWeight.w700))));
      TextSpan ayah(MushafVerse v) => TextSpan(
          text: '${v.text}  ﴿${_digits(v.number)}﴾  ',
          style: TextStyle(color: ink));
      final style = TextStyle(
          fontSize: size, height: 1.91, color: ink, fontFamily: 'serif');
      if (!meaning) {
        spans.add(Text.rich(TextSpan(children: verses.map(ayah).toList()),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.justify,
            style: style));
      } else {
        for (final v in verses) {
          spans.add(Text.rich(ayah(v),
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: style));
          spans.add(Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(v.meaning(t.localeName),
                  style: TextStyle(
                      fontSize: size * .7, color: ink, height: 1.5))));
        }
      }
    }
    return Container(
        margin: const EdgeInsets.symmetric(horizontal: 10),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: Color(paper.bg),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent)),
        child: Container(
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: .42)),
                gradient: LinearGradient(colors: [
                  accent.withValues(alpha: .09),
                  Colors.transparent,
                  Colors.transparent,
                  accent.withValues(alpha: .09)
                ], stops: const [
                  0,
                  .055,
                  .95,
                  1
                ])),
            child: ListView(
                key: PageStorageKey('mushaf-$i'),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                children: [
                  Text('${t.juzN(rows.first.juz)}   ◆   ${t.pageN(i + 1)}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: accent, fontWeight: FontWeight.bold)),
                  Divider(color: accent),
                  ...spans
                ])));
  }

  String _digits(int value) =>
      value.toString().split('').map((d) => '٠١٢٣٤٥٦٧٨٩'[int.parse(d)]).join();
}

/// Two leaves pivot at the binding. Flutter moves the page by a full width;
/// compensate for part of that translation as it rotates into the fold.
class _Leaf extends StatelessWidget {
  final PageController controller;
  final int index;
  final bool rtl;
  final Widget child;
  const _Leaf(
      {required this.controller,
      required this.index,
      required this.rtl,
      required this.child});
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
            animation: controller,
            child: RepaintBoundary(child: child),
            builder: (c, leaf) {
              final offset = (index -
                      (controller.hasClients
                          ? controller.page ?? index.toDouble()
                          : index.toDouble())) *
                  (rtl ? -1 : 1);
              final amount = offset.abs().clamp(0.0, 1.0);
              if (amount < .0001) return leaf!;
              final side = offset.sign;
              final fold =
                  side < 0 ? Alignment.centerRight : Alignment.centerLeft;
              final matrix = Matrix4.identity()
                ..setEntry(3, 2, .0011)
                ..rotateY(side * amount * math.pi * .46);
              return Transform.translate(
                  offset: Offset(
                      -side *
                          box.maxWidth *
                          (amount - (1 - math.cos(amount * math.pi)) * .5),
                      0),
                  child: Transform(
                      alignment: fold,
                      transform: matrix,
                      child: Stack(fit: StackFit.expand, children: [
                        leaf!,
                        IgnorePointer(
                            child: DecoratedBox(
                                decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                        begin: fold,
                                        end: Alignment(-fold.x, 0),
                                        colors: [
                              Colors.black.withValues(alpha: .46 * amount),
                              Colors.white.withValues(alpha: amount * .12),
                              Colors.black.withValues(alpha: amount * .18)
                            ],
                                        stops: const [
                              0,
                              .18,
                              1
                            ]))))
                      ])));
            }));
  }
}
