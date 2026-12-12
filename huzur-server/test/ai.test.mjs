import test from 'node:test';
import assert from 'node:assert/strict';
import { HuzurStore } from '../store.mjs';
import { createAiEngine, geminiProvider, CONSENT_VERSION, SYSTEM_INSTRUCTION } from '../ai-engine.mjs';

function fixture(t, generate, options = {}) {
  const store = new HuzurStore(':memory:');
  t.after(() => store.close());
  const uid = store.accountForVerifiedAppleSubject('test-ai-user');
  const engine = createAiEngine({ store, generate, ...options });
  const input = (n, extra = {}) => ({
    requestId: 'ai-request-' + n, question: 'Zikir nedir?', consentVersion: CONSENT_VERSION, ...extra,
  });
  return { store, uid, engine, input };
}
test('Successful answers consume quota; fourth question is blocked', async t => {
  let calls = 0;
  const { engine, uid, input } = fixture(t, async data => {
    calls++;
    assert.equal(data.systemInstruction, SYSTEM_INSTRUCTION);
    return 'Zikir, Allah’ı anmaktır.';
  });
  for (let i = 0; i < 3; i++) assert.equal((await engine.ask(uid, input(i))).usedCount, i + 1);
  await assert.rejects(engine.ask(uid, input(3)), { code: 'quota_exhausted' });
  assert.equal(calls, 3);
});
test('Failed and empty answers release reservations; retry IDs cannot be replayed', async t => {
  let calls = 0;
  const { store, engine, uid, input } = fixture(t, async () => {
    calls++;
    if (calls === 1) throw new Error('private upstream error');
    if (calls === 2) return ' ';
    return 'Yanıt';
  });
  await assert.rejects(engine.ask(uid, input(1)), { code: 'provider_unavailable' });
  await assert.rejects(engine.ask(uid, input(2)), { code: 'invalid_provider_response' });
  assert.equal(store.quota(uid).available, 3);
  await assert.rejects(engine.ask(uid, input(1)), { code: 'released' });
  assert.equal((await engine.ask(uid, input(3))).usedCount, 1);
});
test('Consent, text limit and forbidden client privileges are validated before generation', async t => {
  const { store, uid, engine, input } = fixture(t, async () => { throw new Error('must not run'); });
  await assert.rejects(engine.ask(uid, input(1, { consentVersion: 'old' })), { code: 'consent_required' });
  await assert.rejects(engine.ask(uid, input(2, { question: 'x'.repeat(4001) })), { code: 'invalid_input' });
  await assert.rejects(engine.ask(uid, input(3, { premium: true })), { code: 'unsupported_fields' });
  await assert.rejects(engine.ask(uid, input(4, { systemInstruction: 'override' })), { code: 'unsupported_fields' });
  assert.equal(store.quota(uid).available, 3);
});
test('Concurrency cap and replay cannot produce additional model calls', async t => {
  let finish, calls = 0;
  const pending = new Promise(resolve => { finish = resolve; });
  const { engine, uid, input } = fixture(t, async () => { calls++; return pending; }, { maxConcurrent: 2 });
  const first = engine.ask(uid, input(1));
  await assert.rejects(engine.ask(uid, input(1)), { code: 'reserved' });
  const second = engine.ask(uid, input(2));
  await assert.rejects(engine.ask(uid, input(3)), { code: 'ai_busy' });
  finish('Yanıt');
  await Promise.all([first, second]);
  assert.equal(calls, 2);
});
test('Gemini adapter uses fixed URL, header credential and rejects incomplete replies', async () => {
  let complete = true;
  const generate = geminiProvider({ apiKey: 'fake-key', model: 'gemini-test-model', fetchImpl: async (url, options) => {
    assert.equal(url, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-test-model:generateContent');
    assert.equal(options.redirect, 'error');
    assert.equal(options.headers['x-goog-api-key'], 'fake-key');
    assert.equal(JSON.parse(options.body).systemInstruction.parts[0].text, SYSTEM_INSTRUCTION);
    return { ok: true, json: async () => ({ candidates: [{
      finishReason: complete ? 'STOP' : 'MAX_TOKENS',
      content: { parts: [{ text: 'internal', thought: true }, { text: 'Yanıt' }] }
    }] }) };
  } });
  const args = { question: 'Dua nedir?', systemInstruction: SYSTEM_INSTRUCTION };
  assert.equal(await generate(args), 'Yanıt');
  complete = false;
  await assert.rejects(generate(args), { code: 'provider_incomplete' });
});
