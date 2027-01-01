import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';

String? normalizeHandle(String raw) {
  final name = raw.trim().toLowerCase();
  return RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(name) ? name : null;
}

bool mayChooseHandle(Iterable<String> providers, bool verified) =>
    providers.contains('apple.com') ||
    (verified && providers.contains('password'));

/// Bound to the opening account. Email and provider display names never enter
/// this form. The old handle is sent as a compare-and-set precondition.
class HandleEditor extends StatefulWidget {
  const HandleEditor(
      {super.key, this.initial, required this.save, required this.current});
  final String? initial;
  final Future<String?> Function(String) save;
  final bool Function() current;
  @override
  State<HandleEditor> createState() => _HandleEditorState();
}

class _HandleEditorState extends State<HandleEditor> {
  late final controller = TextEditingController(text: widget.initial);
  bool busy = false;
  String? error;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    final t = context.l10n;
    FocusScope.of(context).unfocus();
    final handle = normalizeHandle(controller.text);
    if (handle == null) {
      setState(() => error = t.iosHandleNote);
      return;
    }
    if (!widget.current()) {
      setState(() => error = t.iosNoSession);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await widget.save(handle);
      if (!mounted) return;
      if (!widget.current() || saved != handle) {
        error = t.iosNoSession;
      } else if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, handle);
      }
    } on HuzurApiException catch (e) {
      error = switch (e.statusCode) {
        401 || 403 => t.iosReauthNeeded,
        409 || 422 => t.iosUnavailable,
        429 => t.iosTooMany,
        _ => t.iosTryLater,
      };
    } catch (_) {
      error = t.connectionFailedTryAgain;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return Scaffold(
        backgroundColor: CrystalInk.night,
        appBar:
            AppBar(backgroundColor: CrystalInk.night, title: Text(t.iosHandle)),
        body: SafeArea(
            child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(22),
                children: [
              const Icon(Icons.alternate_email_rounded,
                  size: 46, color: CrystalInk.champagne),
              const SizedBox(height: 18),
              Text(t.handlePublicHint,
                  style:
                      const TextStyle(color: CrystalInk.muted, height: 1.45)),
              const SizedBox(height: 16),
              Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: controller,
                    enabled: !busy,
                    maxLength: 24,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9_]'))
                    ],
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                        prefixText: '@', labelText: t.iosHandle),
                  )),
              Text(t.iosHandleNote),
              if (widget.initial != null)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(t.handleRenameHint)),
              if (error != null)
                Semantics(
                    liveRegion: true,
                    child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(error!,
                            style:
                                const TextStyle(color: CrystalInk.champagne)))),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: busy ? null : submit, child: Text(t.saveProfile)),
              if (busy) const LinearProgressIndicator(),
            ])));
  }
}
