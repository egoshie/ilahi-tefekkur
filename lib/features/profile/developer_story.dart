import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/language.dart';
import '../../core/theme/illuminations.dart';

const _gold = Color(0xfff4d49c);

class DeveloperStoryCard extends StatelessWidget {
  const DeveloperStoryCard({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
            color: const Color(0xff113c34),
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const DeveloperLetter())),
                child: Ink(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                        border: Border.all(color: const Color(0x55f6cd8e)),
                        borderRadius: BorderRadius.circular(22),
                        gradient: const LinearGradient(
                            colors: [Color(0xff184a41), Color(0xff112321)],
                            begin: AlignmentDirectional.topStart,
                            end: AlignmentDirectional.bottomEnd)),
                    child: Row(children: [
                      Illumination.rosette.art(46),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(t.developerStory,
                                style: TextStyle(
                                    fontFamily:
                                        t.localeName == 'ar' ? 'Amiri' : 'Lora',
                                    fontSize: 19,
                                    color: _gold,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 6),
                            Text(t.letterInvitation,
                                style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                    height: 1.5))
                          ])),
                      const Icon(Icons.chevron_right, color: _gold)
                    ])))));
  }
}

class DeveloperLetter extends StatelessWidget {
  const DeveloperLetter({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final ar = t.localeName == 'ar';
    final ink = TextStyle(
        fontFamily: ar ? 'Amiri' : 'Lora',
        fontSize: ar ? 23 : 17,
        height: ar ? 1.83 : 1.88,
        color: const Color(0xff382c21));
    final paragraphs = t.developerLetter.split('\n\n');
    return Scaffold(
      backgroundColor: const Color(0xff0b2722),
      appBar: AppBar(
          backgroundColor: const Color(0xff0b2722),
          foregroundColor: _gold,
          title: Text(t.developerStory,
              overflow: TextOverflow.ellipsis,
              style: ink.copyWith(color: _gold, height: 1.2))),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 650),
        child: Scrollbar(
            child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 32),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: _gold),
              borderRadius: BorderRadius.circular(12),
              gradient: const LinearGradient(
                colors: [
                  Color(0xffe9d4ab),
                  Color(0xfffff7e4),
                  Color(0xfffaf0d8),
                  Color(0xffe5cda4)
                ],
                stops: [0, .06, .93, 1],
              ),
            ),
            child: Stack(children: [
              Positioned.fill(
                  child: Container(
                      margin: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                          border: Border.all(color: const Color(0x998f6427)),
                          borderRadius: BorderRadius.circular(5)))),
              const Positioned.fill(
                  child: ManuscriptCorners(paper: true, inset: 8, size: 54)),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 30, 28, 56),
                child: SelectionArea(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: Illumination.rosette.art(64)),
                    const SizedBox(height: 14),
                    Text(t.developerStory,
                        textAlign: TextAlign.center,
                        style: ink.copyWith(
                            fontSize: ar ? 34 : 26,
                            height: 1.38,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xff114e40))),
                    const SizedBox(height: 10),
                    Center(child: Illumination.flourish.art(157, paper: true)),
                    const SizedBox(height: 28),
                    for (final (i, paragraph) in paragraphs.indexed) ...[
                      if (i == 6 || i == 11)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 20),
                            child: Center(
                                child: Illumination.flourish
                                    .art(100, paper: true))),
                      Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: Text(paragraph,
                              style: i == 0
                                  ? ink.copyWith(
                                      fontSize: ar ? 26 : 19,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xff144939))
                                  : ink)),
                    ],
                    Text(t.developerSignature,
                        textAlign: TextAlign.end,
                        style: ink.copyWith(
                            fontWeight: FontWeight.w600,
                            color: const Color(0xff75501c))),
                    const SizedBox(height: 20),
                    Center(child: Illumination.crescent.art(40, paper: true)),
                  ],
                )),
              ),
            ]),
          ),
        )),
      ))),
    );
  }
}

class ScriptureLicenses extends StatelessWidget {
  const ScriptureLicenses({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.description_outlined, color: _gold),
        title: Text(context.l10n.aiLegalNotices),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
            context, MaterialPageRoute<void>(builder: (_) => const _Notices())),
      );
}

class _Notices extends StatefulWidget {
  const _Notices();
  @override
  State<_Notices> createState() => _NoticesState();
}

class _NoticesState extends State<_Notices> {
  late final _text = rootBundle
      .loadString('assets/scripture/SOURCES.txt')
      .timeout(const Duration(seconds: 8));
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.l10n.aiLegalNotices)),
      body: SafeArea(
          child: FutureBuilder<String>(
              future: _text,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text(context.l10n.contentUnavailable));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return ListView(padding: const EdgeInsets.all(18), children: [
                  Text(context.l10n.aiSourceNotice,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  for (final section in snapshot.data!
                      .split(RegExp(r'\n\n(?=Kutsal Kitap • )')))
                    ExpansionTile(
                        title: Text(section.split('\n').first),
                        children: [
                          Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: SelectableText(
                                  section.substring(section.indexOf('\n') + 1),
                                  textDirection: TextDirection.ltr))
                        ]),
                  ExpansionTile(title: const Text('Wikipedia'), children: [
                    SelectableText(
                        '${context.l10n.aiWikiNote}\nhttps://creativecommons.org/licenses/by-sa/4.0/'),
                  ])
                ]);
              })));
}
