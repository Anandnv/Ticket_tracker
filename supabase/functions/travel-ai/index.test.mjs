import assert from 'node:assert/strict';
import test from 'node:test';
import { handleRequest } from './index.ts';

const env = { get: (key) => key === 'OPENAI_API_KEY' ? 'test-only' : undefined };
const request = (body, authorization = 'Bearer test') => new Request('https://example.test/functions/v1/travel-ai', { method: 'POST', headers: { authorization, 'content-type': 'application/json' }, body: JSON.stringify(body) });
const provider = (output, status = 200) => async () => new Response(JSON.stringify({ choices: [{ message: { content: typeof output === 'string' ? output : JSON.stringify(output) } }] }), { status, headers: { 'content-type': 'application/json' } });
const understand = { action: 'understand', text: 'December 10 2026 Thrisur - Dr. Tahsin', doctors: [{ id: 'doctor:tahsin', name: 'Tahsin' }] };
const campaign = (overrides = {}) => ({ date: '2026-12-10', originalLocation: 'Thrisur', suggestedLocation: 'Thrissur', suggestedStationCode: 'TCR', doctorNames: ['Dr. Tahsin'], requiresReview: false, ...overrides });
const review = { action: 'review', version: 'hybrid-routing-v1', doctorIds: ['D001'], campaigns: [], journeys: [], groups: [], validation: { status: 'PASSED', missingJourneys: 0, duplicateJourneys: 0, schedulingConflicts: 0, unresolvedLocations: 0, issues: [] } };

test('requires authentication and reports unavailable without a key', async () => {
  assert.equal((await handleRequest(request(understand, ''))).status, 401);
  const response = await handleRequest(request(understand), { env: { get: () => undefined } });
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, 'not_configured');
});

test('rejects invalid request and invalid AI JSON', async () => {
  assert.equal((await handleRequest(request({ action: 'unknown' }), { env })).status, 400);
  const response = await handleRequest(request(understand), { env, fetcher: provider('not-json') });
  assert.equal(response.status, 502);
  assert.equal((await response.json()).code, 'invalid_ai_json');
});

test('rejects invalid dates and strips incorrect station codes and doctor IDs', async () => {
  const badDate = await handleRequest(request(understand), { env, fetcher: provider({ campaigns: [campaign({ date: '2026-02-31' })], warnings: [] }) });
  assert.equal(badDate.status, 502);
  const response = await handleRequest(request(understand), { env, fetcher: provider({ campaigns: [campaign({ suggestedStationCode: 'ZZZ', doctorMatches: [{ name: 'Tahsin', doctorId: 'invented' }] })], warnings: [] }) });
  assert.equal(response.status, 200);
  const data = await response.json();
  assert.equal(data.campaigns[0].suggestedStationCode, undefined);
  assert.equal(data.campaigns[0].doctorMatches.length, 0);
  assert.equal(data.campaigns[0].requiresReview, true);
  assert.ok(data.warnings.length >= 2);
});

test('provider failure is unavailable and never exposes provider details', async () => {
  const response = await handleRequest(request(understand), { env, fetcher: provider({}, 429) });
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, 'quota');
});

test('review accepts only anonymized doctor IDs and structured issues', async () => {
  const response = await handleRequest(request(review), { env, fetcher: provider({ status: 'warning', issues: [{ type: 'missing_connection', doctorId: 'D999', date: '2026-12-10', description: 'Check', suggestedAction: 'Review', severity: 'high' }] }) });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).issues[0].type, 'invalid_ai_reference');
  const bad = await handleRequest(request({ ...review, doctorIds: ['doctor:suhail'] }), { env, fetcher: provider({ status: 'passed', issues: [] }) });
  assert.equal(bad.status, 400);
});

test('sanitizes patient and contact lines before sending to provider', async () => {
  let sent;
  const fetcher = async (_url, init) => { sent = JSON.parse(init.body); return provider({ campaigns: [campaign()], warnings: [] })(); };
  const response = await handleRequest(request({ ...understand, text: 'December 10 2026 Thrisur - Dr. Tahsin\nPatient: Jane Doe\nPhone: 9876543210' }), { env, fetcher });
  assert.equal(response.status, 200);
  const user = sent.messages[1].content;
  assert.ok(!user.includes('Jane Doe'));
  assert.ok(!user.includes('9876543210'));
  assert.ok(user.includes('Thrisur'));
});


test('configured auth is verified and rejected when the session is invalid', async () => {
  const configured = { get: (key) => key === 'SUPABASE_URL' ? 'https://example.test' : (key === 'SUPABASE_ANON_KEY' ? 'public' : (key === 'OPENAI_API_KEY' ? 'test-only' : undefined)) };
  const rejected = await handleRequest(request(understand), { env: configured, fetcher: async () => new Response('{}', { status: 401 }) });
  assert.equal(rejected.status, 401);
  assert.equal((await rejected.json()).code, 'auth');
});
