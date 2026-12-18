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
  late String _language = widget.initial.answerLanguage;
  late String _learning = widget.initial.learning;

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
                _language = 'app';
                _learning = 'balanced';
              }
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t.adaptivePreviousChats),
            value: _enabled && _previous,
            onChanged:
                _enabled ? (value) => setState(() => _previous = value) : null,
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
              onSelected:
                  _enabled ? (_) => setState(() => _detail = entry.key) : null,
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
              onSelected:
                  _enabled ? (_) => setState(() => _format = entry.key) : null,
            ),
          const SizedBox(height: 10),
          Text(t.adaptiveAnswerLanguage),
          Wrap(spacing: 6, children: [
            for (final entry in {
              'app': t.adaptiveAppLanguage,
              'tr': 'Türkçe',
              'en': 'English',
              'ar': 'العربية',
            }.entries)
              ChoiceChip(
                  label: Text(entry.value),
                  selected: _language == entry.key,
                  onSelected: _enabled
                      ? (_) => setState(() => _language = entry.key)
                      : null),
          ]),
          const SizedBox(height: 10),
          Text(t.adaptiveLearning),
          Wrap(spacing: 6, children: [
            for (final entry in {
              'balanced': t.adaptiveBalanced,
              'examples': t.adaptiveExamples,
              'concepts': t.adaptiveConcepts,
            }.entries)
              ChoiceChip(
                  label: Text(entry.value),
                  selected: _learning == entry.key,
                  onSelected: _enabled
                      ? (_) => setState(() => _learning = entry.key)
                      : null),
          ]),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
        FilledButton(
          onPressed: () => Navigator.pop(
              context,
              AdaptiveMemory(
                enabled: _enabled,
                previousChats: _previous,
                detail: _detail,
                format: _format,
                answerLanguage: _language,
                learning: _learning,
              )),
          child: Text(t.adaptiveSave),
        ),
      ],
    );
  }
}
