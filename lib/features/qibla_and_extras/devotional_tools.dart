import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hijri/hijri_calendar.dart';
import '../../core/services/offline_sacred_repository.dart';
import '../../core/services/prayer_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/glass_container.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';
import '../esma/esmaul_husna_sheet.dart';
import 'mosque_finder.dart';
import '../../core/services/tasbih_session_service.dart';

const _gold = Color(0xffffd58c);
const _mint = Color(0xff85e0cd);
DateTime _date(DateTime d) => DateTime.utc(d.year, d.month, d.day);
typedef HolyDay = ({String name, DateTime date, int remaining});

List<HolyDay> holyDays(DateTime now, AppLocalizations t) {
  final date = _date(now);
  final calendar = HijriCalendar.fromDate(now);
  final events = <HolyDay>[];
  for (final (name, month, day, eve) in [
    (t.mawlid, 3, 12, true),
    (t.raghaib, 7, 1, true),
    (t.miraj, 7, 27, true),
    (t.baraat, 8, 15, true),
    (t.ramadan, 9, 1, false),
    (t.laylat, 9, 27, true),
    (t.eidFitr, 10, 1, false),
    (t.eidAdha, 12, 10, false)
  ]) {
    for (int year = calendar.hYear; year <= calendar.hYear + 1; year++) {
      var next = _date(calendar.hijriToGregorian(year, month, day));
      if (month == 7 && day == 1) {
        next = next.add(Duration(days: (DateTime.friday - next.weekday) % 7));
      }
      if (eve) next = next.subtract(const Duration(days: 1));
      final remaining = next.difference(date).inDays;
      if (remaining < 0) continue;
      events.add((name: name, date: next, remaining: remaining));
      break;
    }
  }
  events.sort((a, b) => a.remaining.compareTo(b.remaining));
  return events;
}

String _hijriLabel(HijriCalendar d, AppLocalizations t) {
  return '${d.hDay} ${_months(t)[d.hMonth - 1]} ${d.hYear}';
}

List<String> _months(AppLocalizations t) => [
      t.muharram,
      t.safar,
      t.rabiI,
      t.rabiIi,
      t.jumadaI,
      t.jumadaIi,
      t.rajab,
      t.shaban,
      t.ramadan,
      t.shawwal,
      t.dhuAlQadah,
      t.dhuAlHijjah
    ];

class DevotionalTools extends ConsumerWidget {
  final VoidCallback? onDhikr;
  const DevotionalTools({super.key, this.onDhikr});
  void _sheet(BuildContext context, String title, Widget content) {
    showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        isScrollControlled: true,
        backgroundColor: const Color(0xff101e22),
        builder: (c) => SafeArea(
            child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(c).height * .77),
                child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(title,
                              style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                  color: _gold)),
                          const SizedBox(height: 14),
                          content
                        ])))));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.l10n;
    final day =
        ref.watch(prayerEngineProvider.select((_) => _date(DateTime.now())));
    final names = localizedNames(OfflineSacredRepository.kAll99EsmaulHusna,
        OfflineSacredRepository.kSurahNamesTr);
    final today =
        names[day.difference(DateTime.utc(2024)).inDays % names.length];
    final next = holyDays(day, t).first;
    Widget tile(
            IconData icon, String title, String subtitle, VoidCallback open) =>
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: GlassContainer(
                borderRadius: 22,
                padding: const EdgeInsets.all(16),
                onTap: open,
                child: Row(children: [
                  CircleAvatar(
                      backgroundColor: _mint.withValues(alpha: .1),
                      child: Icon(icon, color: _mint)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(title,
                            style: const TextStyle(
                                color: _gold,
                                fontWeight: FontWeight.w700,
                                fontSize: 16)),
                        const SizedBox(height: 4),
                        Text(subtitle,
                            style: const TextStyle(
                                height: 1.4,
                                color: Colors.white70,
                                fontSize: 13))
                      ])),
                  const Icon(Icons.chevron_right, color: Colors.white54)
                ])));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      GlassContainer(
          emeraldGlow: true,
          goldAccentBorder: true,
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            Text(t.dailyName,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(color: _mint, fontWeight: FontWeight.w700)),
            Text(today.arabic,
                style:
                    const TextStyle(color: _gold, fontSize: 33, height: 1.8)),
            Text('${today.transliteration} · ${today.turkishMeaning}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(t.dhikrHint,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
            Text(t.dhikrSource(today.dhikrCount, today.reference),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: _gold)),
            Wrap(alignment: WrapAlignment.center, children: [
              if (onDhikr != null)
                FilledButton.icon(
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(t.startDhikr),
                  onPressed: () async {
                    await ref
                        .read(tasbihSessionProvider.notifier)
                        .startEsmaTarget(OfflineSacredRepository
                            .kAll99EsmaulHusna[today.id - 1]);
                    if (context.mounted) onDhikr!();
                  },
                ),
              TextButton.icon(
                  onPressed: () => EsmaulHusnaSheet.show(context,
                      onNavigateToTasbih: onDhikr),
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(t.namesOfAllah))
            ])
          ])),
      tile(
          Icons.calendar_month,
          t.calendarTitle,
          '${_hijriLabel(HijriCalendar.fromDate(day), t)}\n${next.name} · ${next.remaining == 0 ? t.todayLabel : t.daysLeft(next.remaining)}',
          () => _sheet(context, t.calendarTitle, const HijriTools())),
      tile(Icons.mosque_outlined, t.mosques, t.mosqueSearch,
          () => _sheet(context, t.mosques, const MosqueFinder())),
      tile(
          Icons.checklist_rounded,
          t.guide,
          '${t.quickChecklist} · ${t.prayerAlerts}',
          () => _sheet(context, t.guide, const WorshipGuide())),
    ]);
  }
}

class HijriTools extends StatefulWidget {
  const HijriTools({super.key});
  @override
  State<HijriTools> createState() => _HijriToolsState();
}

class _HijriToolsState extends State<HijriTools> {
  DateTime selected = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final local = MaterialLocalizations.of(context);
    final hijri = HijriCalendar.fromDate(selected);
    void convert(int y, int m, int day) {
      final d = day.clamp(1, hijri.getDaysInMonth(y, m));
      setState(() => selected = hijri.hijriToGregorian(y, m, d));
    }

    Widget choice(int value, int start, int end, ValueChanged<int> onChanged,
            {List<String>? names}) =>
        DropdownButton<int>(
            value: value,
            isExpanded: true,
            itemHeight: null,
            items: [
              for (int i = start; i <= end; i++)
                DropdownMenuItem(
                    value: i,
                    child: Text(names?[i - 1] ?? '$i',
                        maxLines: 2, overflow: TextOverflow.ellipsis))
            ],
            onChanged: (v) {
              if (v != null) onChanged(v);
            });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t.hijri, style: const TextStyle(color: _gold)),
      Row(children: [
        Expanded(
            flex: 2,
            child: choice(hijri.hDay, 1, hijri.lengthOfMonth,
                (d) => convert(hijri.hYear, hijri.hMonth, d))),
        Expanded(
            flex: 4,
            child: choice(
                hijri.hMonth, 1, 12, (m) => convert(hijri.hYear, m, hijri.hDay),
                names: _months(t))),
        Expanded(
            flex: 3,
            child: choice(hijri.hYear, 1360, 1499,
                (y) => convert(y, hijri.hMonth, hijri.hDay)))
      ]),
      FilledButton.tonalIcon(
          icon: const Icon(Icons.event),
          label: Text(
              '${t.gregorian} · ${local.formatMediumDate(selected)} · ${selected.year}'),
          onPressed: () async {
            final date = await showDatePicker(
                context: context,
                firstDate: hijri.hijriToGregorian(1360, 1, 1),
                lastDate: hijri.hijriToGregorian(
                    1499, 12, hijri.getDaysInMonth(1499, 12)),
                initialDate: selected);
            if (mounted && date != null) setState(() => selected = date);
          }),
      TextButton(
          onPressed: () => setState(() => selected = DateTime.now()),
          child: Text(t.todayLabel)),
      const Divider(),
      for (final day in holyDays(DateTime.now(), t))
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(day.name,
                        style: const TextStyle(
                            color: _gold, fontWeight: FontWeight.bold)),
                    Text(local.formatShortDate(day.date))
                  ])),
              Flexible(
                  child: Text(
                      day.remaining == 0
                          ? t.todayLabel
                          : t.daysLeft(day.remaining),
                      style: const TextStyle(color: _mint)))
            ])),
      const SizedBox(height: 8),
      Text(t.calendarHint,
          style: const TextStyle(fontSize: 13, color: Colors.white60))
    ]);
  }
}

class WorshipGuide extends ConsumerStatefulWidget {
  const WorshipGuide({super.key});
  @override
  ConsumerState<WorshipGuide> createState() => _WorshipGuideState();
}

class _WorshipGuideState extends ConsumerState<WorshipGuide> {
  final checked = <int>{};
  bool busy = false;
  String? status;
  Future<void> _toggle(bool value) async {
    if (busy) return;
    setState(() => busy = true);
    final service = NotificationAndWidgetService.instance;
    final t = context.l10n;
    final alerts = ref.read(prayerAlertsProvider.notifier);
    try {
      if (value) {
        final engine = ref.read(prayerEngineProvider);
        final success = await service
            .enablePrayerNotifications(
                prayerTimes: ref
                    .read(prayerEngineProvider.notifier)
                    .upcomingPrayerNotificationTimes(days: 5),
                maqam: engine.selectedMaqam,
                preReminderMinutes: engine.preReminderMinutes)
            .timeout(const Duration(seconds: 45));
        if (alerts.mounted) alerts.state = success;
        status = success
            ? t.prayerAndAdvanceAlertsEnabledFor
            : t.notificationsAreDisabledEnableSoundsAnd;
      } else {
        await service
            .disablePrayerNotifications()
            .timeout(const Duration(seconds: 15));
        if (alerts.mounted) alerts.state = false;
        status = t.prayerAlertsTurnedOff;
      }
    } catch (e) {
      debugPrint('Prayer alerts: ${e.runtimeType}');
      status = t.couldNotCompleteThisActionTry;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final minutes =
        ref.watch(prayerEngineProvider.select((s) => s.preReminderMinutes));
    Widget checklist(String title, List<String> steps, int offset) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title,
              style: const TextStyle(
                  color: _gold, fontSize: 18, fontWeight: FontWeight.bold)),
          for (int i = 0; i < steps.length; i++)
            CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(steps[i]),
                value: checked.contains(offset + i),
                onChanged: (yes) => setState(() {
                      if (yes == true) {
                        checked.add(offset + i);
                      } else {
                        checked.remove(offset + i);
                      }
                    })),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(t.prayerAlerts),
          value: ref.watch(prayerAlertsProvider),
          onChanged: busy ? null : _toggle),
      Wrap(spacing: 8, children: [
        for (final n in [0, 5, 10, 15, 30, 60])
          ChoiceChip(
              label: Text(t.min(n)),
              selected: minutes == n,
              onSelected: busy
                  ? null
                  : (_) =>
                      ref.read(prayerEngineProvider.notifier).setPreReminder(n))
      ]),
      if (status != null) Text(status!),
      const Divider(height: 30),
      LinearProgressIndicator(value: checked.length / 9, color: _mint),
      const SizedBox(height: 12),
      checklist(t.wudu,
          [t.cleanIntent, t.washFace, t.washArms, t.wipeHead, t.washFeet], 0),
      const Divider(),
      checklist(
          t.salah, [t.salahStart, t.salahRead, t.salahBow, t.salahFinish], 5),
      TextButton(
          onPressed: () => setState(checked.clear), child: Text(t.clearLabel))
    ]);
  }
}
