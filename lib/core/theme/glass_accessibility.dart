import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One observer for the whole app, including routes opened in the root overlay.
class GlassAccessibility extends StatefulWidget {
  const GlassAccessibility({super.key, required this.child});
  final Widget child;
  @override
  State<GlassAccessibility> createState() => _GlassAccessibilityState();
}

class _GlassAccessibilityState extends State<GlassAccessibility> {
  StreamSubscription<dynamic>? _changes;
  bool _reduce = false, _native = false;
  @override
  void initState() {
    super.initState();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    _changes = const EventChannel('huzur/glass')
        .receiveBroadcastStream()
        .listen((data) {
      if (!mounted || data is! Map) return;
      final reduce = data['reduce'] == true;
      final native = data['native'] == true;
      if (_reduce != reduce || _native != native) {
        setState(() {
          _reduce = reduce;
          _native = native;
        });
      }
    }, onError: (Object error) {
      if (mounted) {
        setState(() {
          _reduce = true;
          _native = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      GlassSettings(reduce: _reduce, native: _native, child: widget.child);
}

class GlassSettings extends InheritedWidget {
  const GlassSettings(
      {super.key,
      required this.reduce,
      required this.native,
      required super.child});
  final bool reduce, native;
  static GlassSettings? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassSettings>();
  static bool opaque(BuildContext context) =>
      of(context)?.reduce == true ||
      MediaQuery.maybeHighContrastOf(context) == true;
  @override
  bool updateShouldNotify(GlassSettings oldWidget) =>
      reduce != oldWidget.reduce || native != oldWidget.native;
}
