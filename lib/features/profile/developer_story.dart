import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/language.dart';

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
                      const Icon(Icons.mark_email_read_outlined,
                          size: 30, color: _gold),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(t.developerStory,
                                style: const TextStyle(
                                    fontSize: 17,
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
    return Scaffold(
        backgroundColor: const Color(0xff0c1b19),
        appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: _gold,
            title: Text(t.developerStory, overflow: TextOverflow.ellipsis)),
        body: SafeArea(
            child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 660),
                    child: SelectionArea(
                        child: ListView(
                            padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
                            children: [
                          const Icon(Icons.history_edu_rounded,
                              color: _gold, size: 44),
                          const SizedBox(height: 28),
                          for (final paragraph
                              in t.developerLetter.split('\n\n'))
                            Padding(
                                padding: const EdgeInsets.only(bottom: 20),
                                child: Text(paragraph,
                                    style: const TextStyle(
                                        fontFamily: 'serif',
                                        fontSize: 18,
                                        height: 1.82,
                                        color: Color(0xfff6eddd)))),
                          const Divider(color: Color(0x50f4d49c)),
                          const SizedBox(height: 14),
                          Text(t.developerSignature,
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                  color: _gold,
                                  fontSize: 17,
                                  fontStyle: FontStyle.italic))
                        ]))))));
  }
}

class ScriptureLicenses extends StatelessWidget {
  const ScriptureLicenses({super.key});
  @override
  Widget build(BuildContext context) => ListTile(
      leading: const Icon(Icons.description_outlined, color: _gold),
      title: Text(context.l10n.sourcesLabel),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (c) => Scaffold(
                  appBar: AppBar(title: Text(c.l10n.sourcesLabel)),
                  body: SafeArea(
                      child: FutureBuilder<String>(
                          future: rootBundle
                              .loadString('assets/scripture/SOURCES.txt'),
                          builder: (c, s) {
                            if (s.hasError) {
                              return Center(
                                  child: Text(c.l10n.contentUnavailable));
                            }
                            if (!s.hasData) {
                              return const Center(
                                  child: CircularProgressIndicator());
                            }
                            return SingleChildScrollView(
                                padding: const EdgeInsets.all(22),
                                child: SelectableText(s.data!,
                                    textDirection: TextDirection.ltr));
                          }))))));
}
