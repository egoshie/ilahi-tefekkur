import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/ai_huzur_screen.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/ai_privacy_consent.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/assistant_service.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/chat_memory.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

class _Access extends StateNotifier<PremiumState>
    implements PremiumServiceNotifier {
  _Access(bool paid)
      : super(PremiumState(
            isPremium: paid,
            accountUid: 'owner',
            activePlanId: paid ? 'annual' : 'free',
            regionalOffer: const RegionalOffer(
                localeCode: 'tr',
                regionLabel: 'TR',
                currencySymbol: 'TL',
                monthlyPrice: '',
                annualPrice: '',
                lifetimePrice: '')));
  @override
  Future<bool> ensurePremiumAccess() async => state.isPremium;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Memory extends ChatMemory {
  _Memory() : super(null);
  ChatThread? thread;
  @override
  Future<List<ChatThread>> read() async => [if (thread != null) thread!];
  @override
  Future<void> save(ChatThread chat) async => thread = chat;
}

class _Service extends AssistantService {
  final actions = <String>[];
  final prompts = <List<Part>>[];
  final instructions = <String>[];
  int rewards = 0;
  int completed = 0;
  Completer<String>? delayed;
  bool sameAccount = true;
  bool verified = true;
  String reply = 'Yanıt geldi.';
  bool failed = true;
  bool modelReady = true;
  @override
  Future<void> checkModel(String uid, {required bool Function() active}) async {
    if (!modelReady) throw AssistantFailure.configuration;
  }

  @override
  bool current(String? uid) => sameAccount;
  @override
  Future<void> prepare(String? uid, {bool refresh = false}) async {
    if (!verified) throw AssistantFailure.device;
  }

  @override
  Future<Map<String, dynamic>> quota(String uid, String function,
      [String? id]) async {
    actions.add(function);
    if (function == 'completeFreeAiQuestion') completed++;
    return {
      'completedCount': completed,
      'usedCount': completed + 1,
      'allowed': true
    };
  }

  @override
  Future<String> generate(String? uid, String instruction, List<Part> parts,
      {required bool Function() active}) async {
    instructions.add(instruction);
    prompts.add(parts);
    if (delayed != null) return delayed!.future;
    if (failed) throw TimeoutException('private error');
    return reply;
  }
}

Future<void> _open(
  WidgetTester w,
  _Service service,
  _Memory memory, {
  String code = 'tr',
  String? uid,
  bool paid = false,
}) async {
  await AiPrivacyConsent.setConsent(uid ?? AiPrivacyConsent.guest, true);
  await w.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        assistantProvider.overrideWithValue(service),
        chatMemoryProvider.overrideWith((_, uid) => memory),
        premiumServiceProvider.overrideWith((_) => _Access(paid)),
        aiAdProvider.overrideWithValue(({required stillEligible}) async {
          service.rewards++;
          return RewardedAdOutcome(stillEligible()
              ? RewardedAdResult.earned
              : RewardedAdResult.dismissed);
        }),
      ],
      child: MaterialApp(
        locale: Locale(code),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: AiHuzurScreen(uid: uid),
      )));
  await w.pumpAndSettle();
}

Future<void> _send(WidgetTester w, [String? question]) async {
  if (question != null) await w.enterText(find.byType(TextField), question);
  await w.tap(find.byIcon(Icons.arrow_upward_rounded));
  await w.pump();
  await w.pump(const Duration(milliseconds: 400));
  if (find.byType(AlertDialog).evaluate().isEmpty) await w.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final code in ['tr', 'en', 'ar']) {
    testWidgets('Welcome notice clears measured composer and keyboard · $code',
        (w) async {
      w.view.devicePixelRatio = 1;
      w.view.physicalSize = const Size(375, 667);
      addTearDown(w.view.resetPhysicalSize);
      addTearDown(w.view.resetDevicePixelRatio);
      addTearDown(w.view.resetViewInsets);
      await _open(w, _Service(), _Memory(),
          uid: 'owner', paid: true, code: code);
      final notice = find.byKey(const ValueKey('welcome-disclaimer'));
      final capsule = find.byKey(const ValueKey('message-capsule'));
      for (final keyboard in [false, true]) {
        if (keyboard) {
          w.view.viewInsets = const FakeViewPadding(bottom: 260);
          await w.enterText(find.byType(TextField), '1\n2\n3');
        }
        await w.pumpAndSettle();
        await w.drag(find.byKey(const ValueKey('assistant-intro')),
            const Offset(0, -1000));
        await w.pumpAndSettle();
        expect(w.getBottomLeft(notice).dy, lessThan(w.getTopLeft(capsule).dy));
        expect(w.getBottomLeft(find.text('1.1 Huzur AI')).dy,
            lessThanOrEqualTo(keyboard ? 407 : 667));
      }
      await w.pumpWidget(const SizedBox());
    });
    testWidgets(
        'Floating composer stays visible and respects reading position · $code',
        (w) async {
      w.view.devicePixelRatio = 1;
      w.view.physicalSize = const Size(375, 667);
      addTearDown(w.view.resetPhysicalSize);
      addTearDown(w.view.resetDevicePixelRatio);
      addTearDown(w.view.resetViewInsets);
      final memory = _Memory()
        ..thread = ChatThread.start(ChatTurn('Yusuf 12:86', 'Metin. ' * 340));
      final s = _Service();
      await _open(w, s, memory, uid: 'owner', paid: true, code: code);
      final thread = find.byKey(const ValueKey('intelligence-thread'));
      final input = find.byType(TextField);
      final label = find.text('1.1 Huzur AI');
      final scroll = w.widget<ListView>(thread).controller!;
      expect(w.getTopLeft(label).dy, greaterThan(w.getBottomLeft(input).dy));
      final height = w.getSize(input).height;
      w.view.viewInsets = const FakeViewPadding(bottom: 280);
      await w.enterText(input, 'Bir\nİki\nÜç');
      await w.pumpAndSettle();
      expect(w.getSize(input).height, greaterThan(height));
      expect(w.getBottomLeft(label).dy, lessThanOrEqualTo(387));
      expect(scroll.position.extentAfter, lessThan(2));
      expect(scroll.position.maxScrollExtent, greaterThan(600));
      await w.timedDrag(
          thread, const Offset(0, 540), const Duration(milliseconds: 780));
      await w.pumpAndSettle();
      expect(scroll.position.extentAfter, greaterThan(40));
      final offset = scroll.offset;
      w.view.resetViewInsets();
      await w.pumpAndSettle();
      expect(scroll.offset, closeTo(offset, 1));
      expect(s.rewards, 0);
      expect(w.takeException(), isNull);
      await w.pumpWidget(const SizedBox());
    });
  }
  test('Earned rewards are isolated between accounts and consumed once',
      () async {
    expect(await AccountQuestionRewards.reserve('A', () async => true), isTrue);
    expect(
        await AccountQuestionRewards.reserve('A', () async => true), isFalse);
    AccountQuestionRewards.release('A');
    expect(await AccountQuestionRewards.earned('A'), isTrue);
    expect(await AccountQuestionRewards.earned('B'), isFalse);
    expect(
        await AccountQuestionRewards.reserve('A', () async => false), isTrue);
    await AccountQuestionRewards.complete('A');
    expect(await AccountQuestionRewards.earned('A'), isFalse);
    expect(
        await AccountQuestionRewards.reserve('A', () async => false), isFalse);
  });
  for (final code in ['tr', 'en', 'ar']) {
    testWidgets(
        '$code standard timeout keeps reward after reopening, retry saves only one turn',
        (w) async {
      final service = _Service();
      final memory = _Memory();
      final t = lookupAppLocalizations(Locale(code));
      const question = 'Namaz nasıl kılınır?';
      await _open(w, service, memory, code: code, uid: 'owner');
      await _send(w, question);
      await w.tap(find.text(t.watchAd));
      await w.pumpAndSettle();
      expect(find.textContaining('[AI-timeout]'), findsOneWidget);
      expect(find.textContaining('private error'), findsNothing);
      expect(find.text(t.aiRetryEarned), findsOneWidget);
      expect(w.widget<TextField>(find.byType(TextField)).controller!.text,
          question);
      expect(service.rewards, 1);
      expect(await AccountQuestionRewards.earned('owner'), isTrue);
      expect(memory.thread, isNull);
      await _open(w, service, memory, code: code, uid: 'owner');
      service.failed = false;
      await _send(w, question);
      expect(service.rewards, 1);
      expect(await AccountQuestionRewards.earned('owner'), isFalse);
      expect(memory.thread!.turns.single.question, question);
      expect(find.text('Yanıt geldi.'), findsOneWidget);
      expect(w.takeException(), isNull);
    });
  }

  testWidgets('App Check failure stops before ad or prompt transmission',
      (w) async {
    final service = _Service()..verified = false;
    await _open(w, service, _Memory(), uid: 'owner');
    await _send(w, 'Selam');
    expect(service.rewards, 0);
    expect(service.prompts, isEmpty);
    expect(find.textContaining('[AI-device]'), findsOneWidget);
    expect(await AccountQuestionRewards.earned('owner'), isFalse);
  });
  testWidgets('unavailable model stops before requesting a Unity ad',
      (w) async {
    final service = _Service()..modelReady = false;
    await _open(w, service, _Memory(), uid: 'owner');
    await _send(w, 'Selam');
    await w.tap(find.text(appText.watchAd));
    await w.pumpAndSettle();
    expect(service.rewards, 0);
    expect(service.prompts, isEmpty);
    expect(find.textContaining('[AI-configuration]'), findsOneWidget);
    expect(await AccountQuestionRewards.earned('owner'), isFalse);
  });
  testWidgets('The app guide must agree with long same-surah playback',
      (w) async {
    final service = _Service()..failed = false;
    await _open(w, service, _Memory(), uid: 'owner', paid: true);
    await _send(w, 'Sesli okuma nasıl çalışır?');
    expect(
        service.instructions.single.contains('en fazla 30 ardışık'), isFalse);
    expect(service.instructions.single.contains('aynı sure'), isTrue);
  });
  testWidgets(
      'Answer tools stay accessible and never spend a reward on feedback or cancelled retry',
      (w) async {
    final service = _Service();
    final memory = _Memory()
      ..thread =
          ChatThread.start(const ChatTurn('Selam', 'İlk satır\nİkinci satır'));
    await _open(w, service, memory, uid: 'owner');
    final feedback = find.byTooltip(appText.adaptiveUnhelpful);
    await w.ensureVisible(feedback);
    await w.pumpAndSettle();
    expect(find.byType(SelectionArea), findsWidgets);
    expect(w.getSize(feedback).shortestSide, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel(appText.adaptiveUnhelpful), findsOneWidget);
    await w.tap(feedback);
    await w.pumpAndSettle();
    expect(memory.thread!.turns.single.feedback, 'unhelpful');
    await w.pump(const Duration(seconds: 6));
    await w.pumpAndSettle();
    final retry = find.byTooltip(appText.adaptiveRetryDraft);
    await w.ensureVisible(retry);
    await w.pumpAndSettle();
    await w.tap(retry);
    await w.pumpAndSettle();
    expect(find.text(appText.adaptiveRetryConfirm), findsOneWidget);
    await w.tap(find.text(appText.cancel));
    await w.pumpAndSettle();
    expect(service.rewards, 0);
    expect(service.prompts, isEmpty);
    expect(w.takeException(), isNull);
  });
  testWidgets('Premium cannot double-send or save a response after logout',
      (w) async {
    final service = _Service()..delayed = Completer<String>();
    final memory = _Memory();
    await _open(w, service, memory, uid: 'owner', paid: true);
    await w.enterText(find.byType(TextField), 'Selam');
    final send = find.byIcon(Icons.arrow_upward_rounded);
    await w.tap(send);
    await w.tap(send);
    await w.pump();
    expect(service.prompts, hasLength(1));
    service.sameAccount = false;
    service.delayed!.complete('private reply');
    await w.pumpAndSettle();
    expect(find.text('private reply'), findsNothing);
    expect(memory.thread, isNull);
    expect(service.rewards, 0);
  });
  for (final paid in [false, true]) {
    testWidgets(
        'signed in paid=$paid releases failed question and retains context',
        (w) async {
      final service = _Service();
      final memory = _Memory()
        ..thread =
            ChatThread.start(const ChatTurn('Benim adım Ece', 'Merhaba'));
      await _open(w, service, memory, uid: 'owner', paid: paid);
      await _send(w, 'Adım ne?');
      if (!paid) {
        await w.tap(find.text(appText.watchAd));
        await w.pumpAndSettle();
      }
      expect(service.completed, 0);
      expect(memory.thread!.turns, hasLength(1));
      service.failed = false;
      await _send(w);
      expect(memory.thread!.turns, hasLength(2));
      expect((service.prompts.last.first as TextPart).text, contains('Ece'));
      expect(service.rewards, paid ? 0 : 1);
      expect(service.actions, isEmpty);
      expect(await AccountQuestionRewards.earned('owner'), isFalse);
      expect(w.takeException(), isNull);
    });
  }

  for (final q in [
    'Bakara Suresi’nin 255. ayetini dinlet.',
    'Yusuf Suresi’nin 86 ile 92. ayetleri arasını oku.',
    'Yusuf 86’dan 92’ye kadar dinlet.',
    'Dua Bırak bölümünü aç.',
    'Huzur Ödülleri’ne git.'
  ]) {
    testWidgets('Local route waits for a tap, without an AI reward: $q',
        (w) async {
      final service = _Service();
      final memory = _Memory();
      await _open(w, service, memory, uid: 'owner');
      await _send(w, q);
      expect(service.rewards, 0);
      expect(service.prompts, isEmpty);
      expect(memory.thread?.turns.single.answer, contains('[[HUZUR_ACTION:'));
      expect(find.byType(AiHuzurScreen), findsOneWidget);
      expect(w.takeException(), isNull);
    });
  }

  testWidgets('Invalid verse fails locally before model or reward request',
      (w) async {
    final service = _Service()..failed = false;
    final memory = _Memory();
    await _open(w, service, memory, uid: 'owner');
    await _send(w, 'Yusuf 12:112');
    expect(find.text(appText.aiInvalidRef), findsOneWidget);
    expect(service.prompts, isEmpty);
    expect(service.rewards, 0);
    expect(memory.thread, isNull);
  });

  testWidgets(
      'Unverified reply preserves the earned credit for one successful retry',
      (w) async {
    final service = _Service()
      ..failed = false
      ..reply = 'Sonuç [[S3]]';
    final memory = _Memory();
    await _open(w, service, memory, uid: 'owner');
    await _send(w, 'Selam');
    await w.tap(find.text(appText.watchAd));
    await w.pumpAndSettle();
    expect(find.text(appText.aiSourceFailed), findsOneWidget);
    expect(await AccountQuestionRewards.earned('owner'), isTrue);
    expect(memory.thread, isNull);
    service.reply = 'Yanıt geldi.';
    await _send(w);
    expect(service.rewards, 1);
    expect(await AccountQuestionRewards.earned('owner'), isFalse);
    expect(memory.thread!.turns, hasLength(1));
  });

  testWidgets(
      'A model cannot insert a playback command, foreground account only',
      (w) async {
    final service = _Service()
      ..failed = false
      ..reply = 'Selam [[HUZUR_ACTION:listen:36]]';
    await _open(w, service, _Memory(), uid: 'owner', paid: true);
    await _send(w, 'Selam');
    expect(find.text(appText.listenToSurah), findsNothing);
    expect(find.textContaining('HUZUR_ACTION'), findsNothing);
    expect(find.byTooltip(appText.aiCopyAnswer), findsWidgets);
    expect(service.rewards, 0);
  });

  testWidgets(
      'Restored Arabic chat exposes validated surah actions on a compact phone',
      (w) async {
    await w.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => w.binding.setSurfaceSize(null));
    final service = _Service();
    final memory = _Memory()
      ..thread = ChatThread.start(const ChatTurn('استمع إلى سورة يس',
          'سورة يس\n\n[[HUZUR_ACTION:open:36]]\n\n[[HUZUR_ACTION:listen:36]]',
          sources: {'q:36:1': 'يس 36:1'}));
    final ar = lookupAppLocalizations(const Locale('ar'));
    await _open(w, service, memory, uid: 'owner', paid: true, code: 'ar');
    expect(find.text(ar.listenToSurah), findsOneWidget);
    expect(find.text('يس 36:1'), findsOneWidget);
    expect(service.prompts, isEmpty);
    expect(service.rewards, 0);
    expect(w.takeException(), isNull);
  });
  test(
      'An earlier Gemini consent does not cover the extended reference context',
      () async {
    SharedPreferences.setMockInitialValues(
        {'huzur_ai_gemini_consent_v2_owner': true});
    expect(await AiPrivacyConsent.hasConsent('owner'), isFalse);
    await AiPrivacyConsent.setConsent('owner', true);
    expect(await AiPrivacyConsent.hasConsent('owner'), isTrue);
    expect(await AiPrivacyConsent.hasConsent('other'), isFalse);
  });
}
