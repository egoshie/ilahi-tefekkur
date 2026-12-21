import '../../core/theme/crystal_ink.dart';
import '../../l10n/readings.dart';
import '../../l10n/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/v42_models.dart';
import '../../core/services/offline_sacred_repository.dart';
import '../../core/services/tasbih_session_service.dart';
import '../../core/theme/glass_container.dart';
import '../../core/theme/liquid_glass_theme.dart';
import '../../core/theme/story_share_sheet.dart';

class EsmaulHusnaSheet extends ConsumerStatefulWidget {
  final VoidCallback? onNavigateToTasbih;

  const EsmaulHusnaSheet({
    super.key,
    this.onNavigateToTasbih,
  });

  static Future<void> show(
    BuildContext context, {
    VoidCallback? onNavigateToTasbih,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EsmaulHusnaSheet(
        onNavigateToTasbih: onNavigateToTasbih,
      ),
    );
  }

  @override
  ConsumerState<EsmaulHusnaSheet> createState() => _EsmaulHusnaSheetState();
}

class _EsmaulHusnaSheetState extends ConsumerState<EsmaulHusnaSheet> {
  String _searchQuery = '';

  List<EsmaulHusnaItem> get _filteredEsmas {
    final all = localizedNames(OfflineSacredRepository.kAll99EsmaulHusna,
        OfflineSacredRepository.kSurahNamesTr);
    if (_searchQuery.trim().isEmpty) return all;

    return all.where((item) {
      final combined =
          '${item.id} ${item.arabic} ${item.transliteration} ${item.turkishMeaning} ${item.reference}';
      return TurkishSearchNormalizer.matches(combined, _searchQuery);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filteredEsmas;

    return DraggableScrollableSheet(
      initialChildSize: 0.90,
      minChildSize: 0.65,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return GlassContainer(
          borderRadius: 34,
          enableBlur: true,
          blurSigma: 26,
          emeraldGlow: true,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: CustomScrollView(
            controller: scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.30),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                            child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.l10n.namesOfAllahShort,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              context.l10n.divineNamesMeaningsSourcesAndDhikr,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.white70),
                            ),
                          ],
                        )),
                        ConstrainedBox(
                            constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width * .3),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: CrystalInk.champagne
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                context.l10n.namesShort(list.length),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: CrystalInk.champagne,
                                ),
                              ),
                            )),
                      ],
                    ),
                    const SizedBox(height: 12),
                    GlassContainer(
                      borderRadius: 16,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 2),
                      child: Row(
                        children: [
                          const BespokeVectorIcon(
                            type: BespokeIconType.searchLens,
                            color: CrystalInk.champagne,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              style: const TextStyle(fontSize: 13.5),
                              textInputAction: TextInputAction.search,
                              onTapOutside: (_) =>
                                  FocusManager.instance.primaryFocus?.unfocus(),
                              decoration: InputDecoration(
                                hintText:
                                    context.l10n.searchByNameMeaningOrNumber,
                                hintStyle: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12.5,
                                ),
                                border: InputBorder.none,
                              ),
                              onChanged: (val) =>
                                  setState(() => _searchQuery = val),
                              onSubmitted: (_) =>
                                  FocusManager.instance.primaryFocus?.unfocus(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ])),
              SliverList.separated(
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final esma = list[index];
                  return GlassContainer(
                    borderRadius: 22,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                "${esma.id}. ${esma.transliteration}",
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: CrystalInk.highlight,
                                ),
                              ),
                            ),
                            Flexible(
                                child: Text(
                              esma.arabic,
                              textAlign: TextAlign.end,
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.w700,
                                color: CrystalInk.champagne,
                              ),
                            )),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          esma.turkishMeaning,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.42,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          context.l10n
                              .dhikrSource(esma.dhikrCount, esma.reference),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: GlassContainer(
                                borderRadius: 14,
                                emeraldGlow: true,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 9),
                                onTap: () async {
                                  HapticFeedback.mediumImpact();
                                  await ref
                                      .read(tasbihSessionProvider.notifier)
                                      .startEsmaTarget(OfflineSacredRepository
                                          .kAll99EsmaulHusna[esma.id - 1]);
                                  if (!mounted || !context.mounted) return;
                                  final navigate = widget.onNavigateToTasbih;
                                  Navigator.of(context).pop();
                                  navigate?.call();
                                },
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const BespokeVectorIcon(
                                      type: BespokeIconType.tasbihRipple,
                                      color: CrystalInk.champagne,
                                      size: 15,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                        child: Text(
                                      textAlign: TextAlign.center,
                                      context.l10n.startDhikr,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: CrystalInk.champagne,
                                      ),
                                    )),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: GlassContainer(
                                borderRadius: 14,
                                goldAccentBorder: true,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 9),
                                onTap: () {
                                  StoryShareSheet.show(
                                    context,
                                    arabic: esma.arabic,
                                    turkishText:
                                        "${esma.transliteration}: ${esma.turkishMeaning}",
                                    reference: context.l10n
                                        .nameOfAllah(esma.id, esma.reference),
                                  );
                                },
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const BespokeVectorIcon(
                                      type: BespokeIconType.instagramStory,
                                      color: CrystalInk.highlight,
                                      size: 15,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                        child: Text(
                                      textAlign: TextAlign.center,
                                      context.l10n.shareStory,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: CrystalInk.highlight,
                                      ),
                                    )),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
