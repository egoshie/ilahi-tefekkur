import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/ambiance_mixer_service.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/theme/glass_container.dart';
import '../paywall/liquid_glass_paywall.dart';

class AmbianceProPanel extends ConsumerStatefulWidget {
  const AmbianceProPanel({super.key});

  @override
  ConsumerState<AmbianceProPanel> createState() => _AmbianceProPanelState();
}

class _AmbianceProPanelState extends ConsumerState<AmbianceProPanel> {
  List<AmbianceMixProfile> _profiles = const [];
  bool _profilesLoading = true;

  @override
  void initState() {
    super.initState();
    _refreshProfiles();
  }

  Future<void> _refreshProfiles() async {
    try {
      final profiles =
          await ref.read(ambianceMixerProvider.notifier).getProfiles();
      if (!mounted) return;
      setState(() {
        _profiles = profiles;
        _profilesLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _profilesLoading = false);
    }
  }

  Future<void> _saveProfile() async {
    final premium = ref.read(premiumServiceProvider);
    if (premium.isLoading) return;
    if (!premium.isPremium) {
      await LiquidGlassPaywallSheet.show(context);
      return;
    }

    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF18231F),
        title: const Text('Ses profilini kaydet',
            style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          maxLength: 24,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Örn. Seher Tefekkürü',
            hintStyle: TextStyle(color: Colors.white54),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || name == null || name.trim().isEmpty) return;

    try {
      await ref.read(ambianceMixerProvider.notifier).saveProfile(name);
      await _refreshProfiles();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ambiyans profili kaydedildi.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Profil kaydedilemedi: $error')),
        );
      }
    }
  }

  Future<void> _loadProfile(String name) async {
    final premium = ref.read(premiumServiceProvider);
    if (premium.isLoading) return;
    if (!premium.isPremium) {
      await LiquidGlassPaywallSheet.show(context);
      return;
    }
    try {
      await ref.read(ambianceMixerProvider.notifier).loadProfile(name);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Profil açılamadı: $error')),
        );
      }
    }
  }

  Future<void> _deleteProfile(String name) async {
    final premium = ref.read(premiumServiceProvider);
    if (premium.isLoading) return;
    if (!premium.isPremium) {
      await LiquidGlassPaywallSheet.show(context);
      return;
    }
    await ref.read(ambianceMixerProvider.notifier).deleteProfile(name);
    await _refreshProfiles();
  }

  IconData _iconFor(String id) {
    switch (id) {
      case 'ney':
        return Icons.music_note_rounded;
      case 'rain':
        return Icons.grain_rounded;
      case 'water':
        return Icons.water_drop_rounded;
      default:
        return Icons.air_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final channels = ref.watch(ambianceMixerProvider);
    final premium = ref.watch(premiumServiceProvider);
    final notifier = ref.read(ambianceMixerProvider.notifier);

    return GlassContainer(
      borderRadius: 26,
      goldAccentBorder: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.graphic_eq_rounded,
                  color: Color(0xFFFFD77A), size: 21),
              const SizedBox(width: 9),
              const Expanded(
                child: Text('Ambiyans Mikseri',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ),
              IconButton(
                tooltip: 'Tüm sesleri durdur',
                onPressed: notifier.stopAll,
                icon: const Icon(Icons.stop_circle_outlined,
                    color: Colors.white70),
              ),
            ],
          ),
          const Text(
            'Ney, yağmur, su ve rüzgâr seslerini ayrı ayrı ayarla. Ses profili kaydetme Huzur Özel kapsamındadır.',
            style: TextStyle(color: Colors.white60, fontSize: 11, height: 1.4),
          ),
          const SizedBox(height: 9),
          for (final channel in channels)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(_iconFor(channel.id),
                          color: const Color(0xFFFFC15A), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(channel.title,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: channel.isPlaying ? 'Durdur' : 'Çal',
                        onPressed: () => notifier.toggleChannel(channel.id),
                        icon: Icon(
                          channel.isPlaying
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_fill_rounded,
                          color: const Color(0xFFFFD77A),
                          size: 25,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: channel.volume.clamp(0.0, 1.0).toDouble(),
                    onChanged: (value) => notifier.setVolume(channel.id, value),
                    activeColor: const Color(0xFFFFA21A),
                    inactiveColor: Colors.white12,
                  ),
                ],
              ),
            ),
          const Divider(color: Colors.white12, height: 20),
          Row(
            children: [
              const Expanded(
                child: Text('Kişisel ses profilleri',
                    style: TextStyle(
                        color: Color(0xFFFFD77A),
                        fontSize: 12,
                        fontWeight: FontWeight.w800)),
              ),
              TextButton.icon(
                onPressed: _saveProfile,
                icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                label: const Text('Kaydet'),
              ),
            ],
          ),
          if (premium.isLoading || _profilesLoading)
            const LinearProgressIndicator(minHeight: 2)
          else if (!premium.isPremium)
            const Text(
                'Kendi ses karışımlarını kaydetmek ve tekrar açmak için Huzur Özel gerekir.',
                style: TextStyle(color: Colors.white54, fontSize: 10.5))
          else if (_profiles.isEmpty)
            const Text('Henüz profil kaydedilmedi.',
                style: TextStyle(color: Colors.white54, fontSize: 10.5))
          else
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final profile in _profiles)
                  InputChip(
                    label: Text(profile.name),
                    onPressed: () => _loadProfile(profile.name),
                    onDeleted: () => _deleteProfile(profile.name),
                    backgroundColor: const Color(0xFF17372F),
                    labelStyle:
                        const TextStyle(color: Colors.white, fontSize: 10.5),
                    deleteIconColor: Colors.white70,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
