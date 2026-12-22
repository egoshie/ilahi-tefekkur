import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/daily_planner_service.dart';
import '../../core/theme/glass_container.dart';

class DailyPlannerScreen extends ConsumerWidget {
  const DailyPlannerScreen({super.key});

  static const Color _accent = CrystalInk.champagne;

  String _weekday(int weekday) {
    final days = [
      appText.monday,
      appText.tuesday,
      appText.wednesday,
      appText.thursday,
      appText.friday,
      appText.saturday,
      appText.sunday,
    ];
    return days[weekday - 1];
  }

  void _showAddTask(BuildContext context, WidgetRef ref, bool isDark) {
    var task = '';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor:
          isDark ? const Color(0xff171e2d) : const Color(0xfffffaf1),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              22,
              20,
              20 + MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.newTask,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : CrystalInk.slate,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  onChanged: (value) => task = value,
                  autofocus: true,
                  maxLength: 70,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (value) {
                    if (value.trim().isEmpty) return;
                    ref.read(dailyPlanProvider.notifier).addTask(value);
                    Navigator.pop(sheetContext);
                  },
                  decoration: InputDecoration(
                    hintText: context.l10n.forExampleReadOnePage,
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      if (task.trim().isEmpty) return;
                      ref.read(dailyPlanProvider.notifier).addTask(task);
                      Navigator.pop(sheetContext);
                    },
                    icon: const Icon(Icons.add),
                    label: Text(context.l10n.addThisTask),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'default_quran':
        return Icons.menu_book_outlined;
      case 'default_hifz':
        return Icons.auto_stories_outlined;
      case 'default_dhikr':
        return Icons.fingerprint;
      case 'default_reflection':
        return Icons.spa_outlined;
      default:
        return Icons.check_circle_outline;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(dailyPlanProvider);
    final notifier = ref.read(dailyPlanProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = isDark ? Colors.white : CrystalInk.slate;
    final muted = isDark ? Colors.white70 : const Color(0xff495974);
    final today = DateTime.now();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      physics: const BouncingScrollPhysics(),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.huzurDailyRoutine,
                    style: const TextStyle(
                      color: _accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.7,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    context.l10n.myDailyPlan,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${_weekday(today.weekday)} • '
                    '${today.day.toString().padLeft(2, '0')}.'
                    '${today.month.toString().padLeft(2, '0')}.'
                    '${today.year}',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: context.l10n.addTask,
              onPressed: () => _showAddTask(context, ref, isDark),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (plan.isLoading)
          const Center(child: CircularProgressIndicator())
        else ...[
          GlassContainer(
            borderRadius: 30,
            lens: true,
            padding: const EdgeInsets.all(18),
            gradientColors: isDark
                ? const [
                    Color(0x98647999),
                    Color(0xc4101626),
                  ]
                : const [
                    Color(0xfffffbf3),
                    Color(0xffe1e8f5),
                  ],
            borderColor:
                isDark ? const Color(0x65d2dbee) : const Color(0x557b879d),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l10n.todaySProgress,
                        style: TextStyle(
                          color: foreground,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Text(
                      '${(plan.progress * 100).round()}%',
                      style: const TextStyle(
                        color: _accent,
                        fontWeight: FontWeight.w900,
                        fontSize: 21,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    value: plan.progress,
                    minHeight: 9,
                    backgroundColor: isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : const Color(0xffbcc8d9),
                    valueColor: const AlwaysStoppedAnimation<Color>(_accent),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(
                      Icons.task_alt_rounded,
                      color: _accent,
                      size: 17,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                        child: Text(
                      context.l10n.completedTasks(
                          plan.completedCount, plan.tasks.length),
                      style: TextStyle(
                        color: muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    )),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.todaySTasks,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => _showAddTask(context, ref, isDark),
                icon: const Icon(Icons.add, size: 17),
                label: Text(context.l10n.addLabel),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (plan.tasks.isEmpty)
            GlassContainer(
              padding: const EdgeInsets.all(20),
              child: Text(
                context.l10n.noTasksTodayAddOneTo,
                style: TextStyle(color: muted),
              ),
            ),
          for (final task in plan.tasks) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: GlassContainer(
                borderRadius: 18,
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 12,
                ),
                onTap: () => notifier.toggleTask(task.id),
                tintColor:
                    isDark ? const Color(0xff354260) : const Color(0xffeaf0fc),
                borderColor: isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : const Color(0x337787a4),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 29,
                      height: 29,
                      decoration: BoxDecoration(
                        color: task.completed
                            ? _accent.withValues(alpha: 0.20)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: task.completed
                              ? _accent
                              : muted.withValues(alpha: 0.55),
                          width: 1.4,
                        ),
                      ),
                      child: task.completed
                          ? const Icon(
                              Icons.check_rounded,
                              color: _accent,
                              size: 19,
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Icon(
                      _categoryIcon(task.id),
                      color: task.completed ? _accent : muted,
                      size: 19,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            switch (task.id) {
                              'default_quran' => context.l10n.taskQuran,
                              'default_hifz' => context.l10n.taskHifz,
                              'default_dhikr' => context.l10n.taskDhikr,
                              'default_reflection' =>
                                context.l10n.taskReflection,
                              _ => task.title,
                            },
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: task.completed ? muted : foreground,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              decoration: task.completed
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            switch (task.id) {
                              'default_quran' => context.l10n.quran,
                              'default_hifz' => context.l10n.hifz,
                              'default_dhikr' => context.l10n.dhikr,
                              'default_reflection' => context.l10n.reflection,
                              _ => context.l10n.personal,
                            },
                            style: TextStyle(
                              color: muted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (task.id.startsWith('custom_'))
                      IconButton(
                        tooltip: context.l10n.deleteTask,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => notifier.removeTask(task.id),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: muted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Center(
            child: Text(
              context.l10n.yourPlanStaysOnThisDevice,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: muted,
                fontSize: 10.5,
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ],
    );
  }
}
