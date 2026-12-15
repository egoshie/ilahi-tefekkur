import 'package:flutter/material.dart';
import '../../l10n/language.dart';
import 'adaptive_memory.dart';

/// Only explicit controls: no automatic sensitive profile extraction.
class AdaptiveMemoryPanel extends StatefulWidget {
  final AdaptiveMemory initial;
  const AdaptiveMemoryPanel({super.key, required this.initial});

  @override
  State<AdaptiveMemoryPanel> createState() => _AdaptiveMemoryPanelState();
}

class _AdaptiveMemoryPanelState extends State<AdaptiveMemoryPanel> {
  late bool _enabled = widget.initial.enabled;
  late bool _previous = widget.initial.previousChats;
  late String _detail = widget.initial.detail;
  late String _format = widget.initial.format;

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return AlertDialog(
      backgroundColor: const Color(0xff20232c),
      scrollable: true,
      title: Text(t.adaptiveMemoryTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.adaptiveMemoryLocal),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t.adaptiveMemoryTitle),
            value: _enabled,
            onChanged: (value) => setState(() {
              _enabled = value;
              if (!value) {
                _previous = false;
                _detail = 'balanced';
                _format = 'paragraphs';
              }
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t.adaptivePreviousChats),
            value: _enabled && _previous,
            onChanged: _enabled
                ? (value) => setState(() => _previous = value) : null,
          ),
          Text(t.adaptiveDetail),
          for (final entry in {
            'brief': t.adaptiveBrief,
            'balanced': t.adaptiveBalanced,
            'detailed': t.adaptiveDetailed,
          }.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: _detail == entry.key,
              onSelected: _enabled
                  ? (_) => setState(() => _detail = entry.key) : null,
            ),
          const SizedBox(height: 10),
          Text(t.adaptiveFormat),
          for (final entry in {
            'paragraphs': t.adaptiveParagraphs,
            'steps': t.adaptiveSteps,
          }.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: _format == entry.key,
              onSelected: _enabled
                  ? (_) => setState(() => _format = entry.key) : null,
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
        FilledButton(
          onPressed: () => Navigator.pop(context, AdaptiveMemory(
            enabled: _enabled, previousChats: _previous,
            detail: _detail, format: _format,
          )),
          child: Text(t.adaptiveSave),
        ),
      ],
    );
  }
}
