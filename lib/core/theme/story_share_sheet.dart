import 'package:flutter/foundation.dart';
import 'illuminations.dart';
import '../../l10n/language.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:share_plus/share_plus.dart';
import 'dart:math' as math;

const String _huzurShareMarkSvg = r'''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
  <defs>
    <linearGradient id="huzurGold" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#FFF0B4"/>
      <stop offset="0.42" stop-color="#D8AE58"/>
      <stop offset="1" stop-color="#8B5D19"/>
    </linearGradient>
  </defs>
  <path d="M11 51V29.5C11 17.9 20.4 9 32 9s21 8.9 21 20.5V51"
        fill="none" stroke="url(#huzurGold)" stroke-width="4.2"
        stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M22 51V30.5c0-5.5 4.5-10 10-10s10 4.5 10 10V51"
        fill="none" stroke="url(#huzurGold)" stroke-width="4.2"
        stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M7 52.5h50M32 20.5v31" fill="none"
        stroke="url(#huzurGold)" stroke-width="4.2"
        stroke-linecap="round"/>
  <path d="M15 42h8M41 42h8" fill="none" stroke="#FFF0B4"
        stroke-width="2.1" stroke-linecap="round" opacity=".9"/>
</svg>
''';

class StoryShareSheet extends StatefulWidget {
  final String arabic;
  final String turkishText;
  final String reference;
  final String? category;
  // Only the separate single-use sheet can select the new design.
  final bool Function()? canExportGarden;

  const StoryShareSheet({
    super.key,
    required this.arabic,
    required this.turkishText,
    required this.reference,
    this.category,
    this.canExportGarden,
  });

  static Future<void> show(
    BuildContext context, {
    String arabic = '',
    String? turkishText,
    String? turkish,
    String reference = '',
    String? category,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StoryShareSheet(
        arabic: arabic,
        turkishText: turkishText ?? turkish ?? '',
        reference: reference,
        category: category,
      ),
    );
  }

  @override
  State<StoryShareSheet> createState() => _StoryShareSheetState();
}

typedef HuzurStoryShareSheet = StoryShareSheet;

enum _Destination { instagram, system, photos, whatsapp }

enum StudioTheme {
  emerald(0xff0e4539, 0xff031d1c, 0xffffda88),
  sky(0xff192b54, 0xff030914, 0xffc2daff),
  parchment(0xfffcf2d8, 0xffe8d3ab, 0xff775121),
  kaaba(0xff704735, 0xff151525, 0xffffce84),
  glass(0xff07374c, 0xff212449, 0xff9fffea),
  garden(0xff38254c, 0xff082b32, 0xffffdb9a);

  final int top, bottom, accent;
  const StudioTheme(this.top, this.bottom, this.accent);
  Illumination get emblem => switch (this) {
        StudioTheme.sky || StudioTheme.garden => Illumination.crescent,
        StudioTheme.kaaba => Illumination.kaaba,
        StudioTheme.parchment => Illumination.corner,
        StudioTheme.emerald || StudioTheme.glass => Illumination.rosette,
      };
}

class _StoryShareSheetState extends State<StoryShareSheet> {
  static const channel = MethodChannel('com.ilahi.tefekkur/media');
  static const link = 'https://185.246.113.16.nip.io/open';
  final boundary = GlobalKey();
  bool get special => widget.canExportGarden != null;
  late StudioTheme tone = special ? StudioTheme.garden : StudioTheme.emerald;
  bool get allowed => widget.canExportGarden?.call() ?? true;
  void _delivered() {
    if (mounted && special && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, true);
    }
  }

  bool story = true, arabic = true, brand = true, serif = true, busy = false;
  TextAlign alignment = TextAlign.center;
  String? feedback;

  Future<void> _share(_Destination route) async {
    if (busy || !allowed) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      await WidgetsBinding.instance.endOfFrame
          .timeout(const Duration(seconds: 5));
      final box =
          boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (box == null || !mounted) return;
      final image = await box.toImage(pixelRatio: 3.0);
      late final Uint8List bytes;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw const FormatException();
        bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
      if (!mounted || !allowed) return;
      final t = context.l10n;
      if (route != _Destination.system) {
        final method = switch (route) {
          _Destination.instagram => 'shareToInstagramStory',
          _Destination.photos => 'saveImageToGallery',
          _ => 'shareToWhatsAppDirect',
        };
        bool ok = false;
        try {
          ok = await channel.invokeMethod<bool>(method, {
                'bytes': bytes,
                if (route == _Destination.whatsapp)
                  'text':
                      t.shareText(widget.turkishText, widget.reference, link)
              }).timeout(const Duration(seconds: 25)) ??
              false;
        } on MissingPluginException {
          ok = false;
        } on PlatformException {
          ok = false;
        }
        if (ok) _delivered();
        if (ok || route == _Destination.photos) {
          feedback = switch (route) {
            _Destination.instagram => t.yourHuzurStoryIsReadyIn,
            _Destination.photos =>
              ok ? t.savedTheImageToPhotos : t.couldNotSaveTheImage,
            _ => t.whatsappSharingOpened
          };
          return;
        }
      }
      if (!mounted || !allowed) return;
      final anchor = context.findRenderObject() as RenderBox;
      final result = await Share.shareXFiles(
              [XFile.fromData(bytes, mimeType: 'image/png')],
              fileNameOverrides: ['Huzur-${story ? "story" : "post"}.png'],
              sharePositionOrigin:
                  anchor.localToGlobal(Offset.zero) & anchor.size)
          .timeout(const Duration(minutes: 3));
      if (result.status == ShareResultStatus.success) _delivered();
      if (result.status == ShareResultStatus.unavailable) {
        feedback = t.couldNotShareThisItem;
      }
    } catch (e) {
      debugPrint('Studio export: ${e.runtimeType}');
      if (mounted) feedback = context.l10n.couldNotShareThisItem;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final names = [
      t.goldGreen,
      t.stars,
      t.paper,
      t.kaabaSky,
      t.crystalTemplate,
      t.nightGarden
    ];
    final options = SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
        child: Column(children: [
          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
            ChoiceChip(
                label: Text(t.storyFormat),
                selected: story,
                onSelected: (_) => setState(() => story = true)),
            ChoiceChip(
                label: Text(t.postFormat),
                selected: !story,
                onSelected: (_) => setState(() => story = false))
          ]),
          Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
            for (final option in StudioTheme.values
                .where((o) => (o == StudioTheme.garden) == special))
              ChoiceChip(
                  showCheckmark: false,
                  avatar: CircleAvatar(
                      backgroundColor: Color(option.top),
                      child: option.emblem
                          .art(18, paper: option == StudioTheme.parchment)),
                  selected: tone == option,
                  label: Text(names[option.index]),
                  onSelected: (_) => setState(() => tone = option))
          ]),
          Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                    onPressed: () => setState(() => serif = !serif),
                    icon: const Icon(Icons.font_download_outlined),
                    label: Text(serif ? t.serifStyle : t.modernStyle)),
                for (final (align, label, icon) in [
                  (TextAlign.start, t.alignStart, Icons.format_align_left),
                  (TextAlign.center, t.alignCenter, Icons.format_align_center),
                  (TextAlign.end, t.alignEnd, Icons.format_align_right)
                ])
                  IconButton(
                      tooltip: label,
                      isSelected: alignment == align,
                      color: align == alignment
                          ? const Color(0xffffd585)
                          : Colors.white54,
                      onPressed: () => setState(() => alignment = align),
                      icon: Icon(icon)),
              ]),
          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
            if (widget.arabic.isNotEmpty && widget.turkishText.isNotEmpty)
              FilterChip(
                  selected: arabic,
                  label: Text(t.arabicText),
                  onSelected: (v) => setState(() => arabic = v)),
            FilterChip(
                selected: brand,
                label: Text(t.brandLabel),
                onSelected: (v) => setState(() => brand = v))
          ]),
          const SizedBox(height: 8),
          if (feedback != null) Text(feedback!, textAlign: TextAlign.center),
          Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (story)
                  FilledButton.icon(
                      onPressed: () => _share(_Destination.instagram),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: Text(t.instagramStory)),
                FilledButton.tonalIcon(
                    onPressed: () => _share(_Destination.system),
                    icon: const Icon(Icons.ios_share),
                    label: Text(t.systemShare)),
                if (defaultTargetPlatform == TargetPlatform.iOS) ...[
                  IconButton(
                      tooltip: t.downloadImage,
                      onPressed: () => _share(_Destination.photos),
                      icon: const Icon(Icons.download_rounded)),
                  IconButton(
                      tooltip: 'WhatsApp',
                      onPressed: () => _share(_Destination.whatsapp),
                      icon: const Icon(Icons.chat_bubble_outline))
                ],
                IconButton(
                    tooltip: t.copyApp,
                    onPressed: () async {
                      await Clipboard.setData(const ClipboardData(text: link));
                      if (mounted) {
                        setState(() => feedback = t.huzurLinkCopiedAddItWith);
                      }
                    },
                    icon: const Icon(Icons.link))
              ])
        ]));
    final preview = Padding(
        padding: const EdgeInsets.all(8),
        child: FittedBox(
            child: RepaintBoundary(
                key: boundary,
                child: StudioPrint(
                    theme: tone,
                    story: story,
                    serif: serif,
                    brand: brand,
                    alignment: alignment,
                    arabic: arabic || widget.turkishText.isEmpty
                        ? widget.arabic
                        : '',
                    translation: widget.turkishText,
                    reference: widget.reference,
                    category: widget.category))));
    return PopScope(
        canPop: !busy,
        child: FractionallySizedBox(
            heightFactor: .96,
            child: Material(
                color: const Color(0xff101a1e),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(26)),
                child: SafeArea(
                    child: Column(children: [
                  Padding(
                      padding: const EdgeInsetsDirectional.only(start: 18),
                      child: Row(children: [
                        Expanded(
                            child: Text(t.studio,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                    color: Color(0xffffdc99)))),
                        Text(story ? '1080 × 1920' : '1080 × 1350',
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(fontSize: 12)),
                        if (!busy) const CloseButton()
                      ])),
                  if (busy) const LinearProgressIndicator(),
                  Expanded(
                      child: AbsorbPointer(
                          absorbing: busy,
                          child: Flex(
                              direction: MediaQuery.orientationOf(context) ==
                                      Orientation.landscape
                                  ? Axis.horizontal
                                  : Axis.vertical,
                              children: [
                                Expanded(flex: 6, child: preview),
                                Expanded(flex: 5, child: options)
                              ])))
                ])))));
  }
}

/// The preview is scaled outside the repaint boundary. Export dimensions are
/// independent of device density, text size, rotation and split-screen width.
class StudioPrint extends StatelessWidget {
  final StudioTheme theme;
  final bool story, serif, brand;
  final TextAlign alignment;
  final String arabic, translation, reference;
  final String? category;
  const StudioPrint(
      {super.key,
      required this.theme,
      required this.story,
      required this.arabic,
      required this.translation,
      required this.reference,
      this.category,
      this.serif = true,
      this.brand = true,
      this.alignment = TextAlign.center});
  @override
  Widget build(BuildContext context) {
    final paper = theme == StudioTheme.parchment;
    final color = Color(theme.accent);
    final kaaba = theme == StudioTheme.kaaba;
    final trBible = category == 'bible' && context.l10n.localeName == 'tr';
    final source = trBible
        ? 'YTC © 2023–2025 İsmail Serinken · eBible.org · CC BY-ND 4.0'
        : category == 'original' || category == 'bible'
            ? 'eBible.org'
            : category == 'quran' && arabic.trim().isNotEmpty
                ? 'Tanzil Project · tanzil.net'
                : '';
    return SizedBox(
        width: 360,
        height: story ? 640 : 450,
        child: MediaQuery.withNoTextScaling(
            child: CustomPaint(
                painter: _Backdrop(theme),
                child: Stack(fit: StackFit.expand, children: [
                  ManuscriptCorners(
                      paper: paper,
                      inset: theme == StudioTheme.glass ? 22 : 16),
                  if (kaaba)
                    Positioned(
                        bottom: story ? 37 : 22,
                        left: 0,
                        right: 0,
                        child: Center(
                            child: Illumination.kaaba.art(story ? 94 : 70))),
                  Padding(
                      padding: EdgeInsets.fromLTRB(34, story ? 62 : 33, 34,
                          kaaba ? (story ? 125 : 90) : (story ? 64 : 36)),
                      child: Column(children: [
                        if (!kaaba) ...[
                          (paper ? Illumination.rosette : theme.emblem)
                              .art(story ? 48 : 34),
                          const SizedBox(height: 8),
                        ],
                        if (brand)
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (!paper)
                                  SvgPicture.string(_huzurShareMarkSvg,
                                      width: 27),
                                const SizedBox(width: 6),
                                Text('H U Z U R',
                                    style: TextStyle(
                                        color: color,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        letterSpacing: 2))
                              ]),
                        const SizedBox(height: 14),
                        Expanded(
                            child: Center(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: SizedBox(
                                        width: 294,
                                        child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (arabic.isNotEmpty)
                                                Text(arabic,
                                                    textAlign: alignment,
                                                    textDirection:
                                                        TextDirection.rtl,
                                                    style: TextStyle(
                                                        color: color,
                                                        fontFamily: serif
                                                            ? 'Amiri'
                                                            : null,
                                                        height: 1.78,
                                                        fontSize: 29,
                                                        fontWeight:
                                                            FontWeight.w600)),
                                              if (arabic.isNotEmpty &&
                                                  translation.isNotEmpty)
                                                Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        vertical: 15),
                                                    child: Center(
                                                        child: Illumination
                                                            .flourish
                                                            .art(136,
                                                                paper: paper))),
                                              if (translation.isNotEmpty)
                                                Text(translation,
                                                    textAlign: alignment,
                                                    style: TextStyle(
                                                        color: paper
                                                            ? const Color(
                                                                0xff382516)
                                                            : const Color(
                                                                0xfffffaed),
                                                        height: 1.44,
                                                        fontSize: arabic.isEmpty
                                                            ? 29
                                                            : 21,
                                                        fontFamily: serif
                                                            ? (context.l10n
                                                                        .localeName ==
                                                                    'ar'
                                                                ? 'Amiri'
                                                                : 'Lora')
                                                            : null,
                                                        fontWeight: serif
                                                            ? FontWeight.w400
                                                            : FontWeight.w600)),
                                            ]))))),
                        const SizedBox(height: 12),
                        if (translation.isEmpty || arabic.isEmpty) ...[
                          Illumination.flourish.art(124, paper: paper),
                          const SizedBox(height: 8)
                        ],
                        FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(reference,
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: color))),
                        if (source.isNotEmpty)
                          Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(source,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 9, color: color)))
                      ])),
                ]))));
  }
}

class _Backdrop extends CustomPainter {
  final StudioTheme theme;
  _Backdrop(this.theme);
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    final gold = Color(theme.accent);
    c.drawRect(
        r,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(theme.top), Color(theme.bottom)]).createShader(r));
    if (theme == StudioTheme.sky || theme == StudioTheme.kaaba) {
      final rand = math.Random(121);
      for (int i = 0; i < 255; i++) {
        final p =
            Offset(rand.nextDouble() * s.width, rand.nextDouble() * s.height);
        c.drawCircle(p, rand.nextDouble() * 1.05,
            Paint()..color = gold.withValues(alpha: rand.nextDouble() * .5));
      }
    }
    if (theme == StudioTheme.garden) {
      // Layered indigo garden, drawn at export resolution.
      final ink = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9;
      for (final center in [
        const Offset(0, 0),
        Offset(s.width, s.height),
        Offset(s.width, 0),
        Offset(0, s.height)
      ]) {
        c.save();
        c.clipRect(r);
        c.translate(center.dx, center.dy);
        for (var i = 0; i < 24; i++) {
          c.rotate(math.pi / 12);
          ink.color = gold.withValues(alpha: .32);
          c.drawOval(const Rect.fromLTWH(-9, 8, 18, 96), ink);
          ink.color = const Color(0x706cdab1);
          c.drawOval(const Rect.fromLTWH(-6, 12, 12, 55), ink);
          c.drawCircle(const Offset(0, 112), 1.8, ink);
        }
        c.restore();
      }
    }
    if (theme == StudioTheme.glass) {
      for (final center in [const Offset(40, 28), Offset(314, s.height - 33)]) {
        c.drawCircle(
            center,
            180,
            Paint()
              ..shader = RadialGradient(colors: [
                center.dx < 100
                    ? const Color(0xff389790)
                    : const Color(0xff785995),
                Colors.transparent
              ]).createShader(Rect.fromCircle(center: center, radius: 180)));
      }
      c.drawRRect(
          RRect.fromRectAndRadius(r.deflate(17), const Radius.circular(32)),
          Paint()..color = Colors.white.withValues(alpha: .09));
    } else if (theme == StudioTheme.emerald || theme == StudioTheme.parchment) {
      for (final y in [0.0, s.height]) {
        c.save();
        c.translate(180, y);
        for (int i = 0; i < 16; i++) {
          c.rotate(math.pi / 8);
          c.drawOval(
              const Rect.fromLTWH(-10, -55, 20, 55),
              Paint()
                ..style = PaintingStyle.stroke
                ..color = gold.withValues(alpha: .16));
        }
        c.restore();
      }
    }
    for (final d in [10.0, 15.0]) {
      c.drawRRect(
          RRect.fromRectAndRadius(r.deflate(d),
              Radius.circular(theme == StudioTheme.glass ? 34 : 10)),
          Paint()
            ..color = gold.withValues(alpha: d == 10 ? .55 : .24)
            ..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(_Backdrop old) => theme != old.theme;
}
