import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../l10n/language.dart';

/// Render the exact release documents as selectable text, without a web view
/// or remote scripts. Each language is bundled for offline reading.
class LegalDocument extends StatefulWidget {
  final bool privacy;
  const LegalDocument({super.key, required this.privacy});

  @override
  State<LegalDocument> createState() => _LegalDocumentState();
}

class _LegalDocumentState extends State<LegalDocument> {
  String _lang = '';
  late Future<List<(bool, String)>> _document;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = context.l10n.localeName;
    if (next != _lang) {
      _lang = next;
      _document = _read();
    }
  }

  Future<List<(bool, String)>> _read() async {
    final language = _lang;
    // The bundled legal pages are small. Decode the exact byte range, with
    // the same loading path above and below the 50 KiB loadString threshold.
    final bytes = await DefaultAssetBundle.of(context)
        .load(widget.privacy ? 'docs/privacy.html' : 'docs/eula.html')
        .timeout(const Duration(seconds: 8));
    final source = utf8.decode(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
    final page = html.parse(source);
    final content = page.querySelector('.glass-card article[lang="$language"]');
    if (content == null) throw const FormatException();
    content.querySelector('nav')?.remove();
    for (final br in content.querySelectorAll('br')) {
      br.replaceWith(dom.Text('\n'));
    }
    for (final link in content.querySelectorAll('a[href^="https://"]')) {
      link.append(dom.Text(' (${link.attributes["href"]})'));
    }
    return [
      for (final node in content
          .querySelectorAll('h1, h2, h3, .meta-box, .highlight-box, p, li'))
        (node.localName!.startsWith('h'), node.text.trim()),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text(
              widget.privacy
                  ? context.l10n.privacyPolicy
                  : context.l10n.termsOfUse,
              overflow: TextOverflow.ellipsis)),
      body: SafeArea(
          child: FutureBuilder(
        future: _document,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(context.l10n.contentUnavailable));
          }
          final rows = snapshot.data;
          if (rows == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return Directionality(
            textDirection:
                _lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: SelectionArea(
                key: ValueKey(_lang),
                child: ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final (heading, value) = rows[index];
                    return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Text(value,
                            locale: Locale(_lang),
                            style: TextStyle(
                                height: 1.6,
                                fontSize: heading ? 18 : 15,
                                fontWeight: heading
                                    ? FontWeight.bold
                                    : FontWeight.normal)));
                  },
                )),
          );
        },
      )));
}
