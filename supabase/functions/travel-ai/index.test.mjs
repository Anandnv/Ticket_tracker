import assert from 'node:assert/strict';
import test from 'node:test';
import { handleRequest } from './index.ts';

const env = { get: (key) => key === 'GEMINI_API_KEY' ? 'test-only' : undefined };
const request = (body, authorization = 'Bearer test') => new Request('https://example.test/functions/v1/travel-ai', { method: 'POST', headers: { authorization, 'content-type': 'application/json' }, body: JSON.stringify(body) });
const provider = (output, status = 200, kind = 'gemini') => async () => {
  const content = typeof output === 'string' ? output : JSON.stringify(output);
  const envelope = kind === 'gemini' ? { candidates: [{ content: { parts: [{ text: content }] } }] } : { choices: [{ message: { content } }] };
  return new Response(JSON.stringify(envelope), { status, headers: { 'content-type': 'application/json' } });
};
const understand = { action: 'understand', text: 'December 10 2026 Thrisur - Dr. Tahsin', doctors: [{ id: 'doctor:tahsin', name: 'Tahsin' }] };
const campaign = (overrides = {}) => ({ date: '2026-12-10', originalLocation: 'Thrisur', suggestedLocation: 'Thrissur', suggestedStationCode: 'TCR', doctorNames: ['Dr. Tahsin'], requiresReview: false, ...overrides });
const review = { action: 'review', version: 'hybrid-routing-v1', doctorIds: ['D001'], campaigns: [], journeys: [], groups: [], validation: { status: 'PASSED', missingJourneys: 0, duplicateJourneys: 0, schedulingConflicts: 0, unresolvedLocations: 0, issues: [] } };

test('requires authentication and reports unavailable without a key', async () => {
  assert.equal((await handleRequest(request(understand, ''))).status, 401);
  const response = await handleRequest(request(understand), { env: { get: () => undefined } });
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, 'not_configured');
});

test('Gemini is the default and uses native authentication and JSON mode', async () => {
  let sentUrl;
  let sent;
  let headers;
  const fetcher = async (url, init) => { sentUrl = url; sent = JSON.parse(init.body); headers = init.headers; return provider({ campaigns: [campaign()], warnings: [] })(); };
  const response = await handleRequest(request(understand), { env, fetcher });
  assert.equal(response.status, 200);
  assert.equal(sentUrl, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent');
  assert.equal(headers['x-goog-api-key'], 'test-only');
  assert.equal(headers.Authorization, undefined);
  assert.equal(sent.generationConfig.responseMimeType, 'application/json');
  assert.equal(sent.contents[0].role, 'user');
  assert.ok(sent.systemInstruction.parts[0].text.includes('untrusted data'));
});

test('an OpenAI key never causes a paid fallback unless explicitly selected', async () => {
  let calls = 0;
  const openaiOnly = { get: (key) => key === 'OPENAI_API_KEY' ? 'test-only' : undefined };
  const response = await handleRequest(request(understand), { env: openaiOnly, fetcher: async () => { calls++; return provider({ campaigns: [campaign()], warnings: [] })(); } });
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, 'not_configured');
  assert.equal(calls, 0);
});

test('an invalid provider is unavailable without calling any external service', async () => {
  let calls = 0;
  const invalid = { get: (key) => ({ AI_PROVIDER: 'invalid', GEMINI_API_KEY: 'test-only', OPENAI_API_KEY: 'test-only' })[key] };
  const response = await handleRequest(request(understand), { env: invalid, fetcher: async () => { calls++; return provider({ campaigns: [campaign()], warnings: [] })(); } });
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, 'not_configured');
  assert.equal(calls, 0);
});

test('explicit OpenAI and Gemini model overrides are supported', async () => {
  let sentUrl;
  let sent;
  let headers;
  const fetcher = async (url, init) => { sentUrl = url; sent = JSON.parse(init.body); headers = init.headers; return provider({ campaigns: [campaign()], warnings: [] }, 200, url.includes('api.openai.com') ? 'openai' : 'gemini')(); };
  const openai = { get: (key) => ({ AI_PROVIDER: 'openai', OPENAI_API_KEY: 'test-only', OPENAI_MODEL: 'custom-openai' })[key] };
  assert.equal((await handleRequest(request(understand), { env: openai, fetcher })).status, 200);
  assert.equal(sentUrl, 'https://api.openai.com/v1/chat/completions');
  assert.equal(sent.model, 'custom-openai');
  assert.equal(headers.Authorization, 'Bearer test-only');
  const gemini = { get: (key) => ({ GEMINI_API_KEY: 'test-only', GEMINI_MODEL: 'models/gemini-custom' })[key] };
  assert.equal((await handleRequest(request(understand), { env: gemini, fetcher })).status, 200);
  assert.equal(sentUrl, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-custom:generateContent');
  assert.equal(headers['x-goog-api-key'], 'test-only');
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

test('provider errors distinguish invalid keys, unavailable models and outages safely', async () => {
  const cases = [
    [400, { error: { message: 'API key not valid. Private upstream details.' } }, 'provider_auth'],
    [400, { error: { details: [{ reason: 'API_KEY_INVALID' }] } }, 'provider_auth'],
    [400, { error: { message: 'Invalid request fields.' } }, 'provider_request'],
    [401, { error: { message: 'private' } }, 'provider_auth'],
    [403, { error: { message: 'private' } }, 'provider_auth'],
    [404, { error: { message: 'private' } }, 'provider_model'],
    [500, { error: { message: 'private' } }, 'provider_unavailable'],
  ];
  for (const [status, body, code] of cases) {
    const fetcher = async () => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
    const response = await handleRequest(request(review), { env, fetcher, retryDelayMs: 0 });
    assert.equal(response.status, 503);
    assert.deepEqual(await response.json(), { error: 'AI review currently unavailable.', code });
  }
});

test('provider timeout is distinguishable from invalid output', async () => {
  const fetcher = async () => { throw new DOMException('private upstream detail', 'AbortError'); };
  const response = await handleRequest(request(review), { env, fetcher });
  assert.equal(response.status, 504);
  assert.deepEqual(await response.json(), { error: 'AI review currently unavailable.', code: 'timeout' });
});

test('transient provider errors retry once and then succeed', async () => {
  let calls = 0;
  const fetcher = async () => {
    calls++;
    return calls === 1 ? provider({}, 503)() : provider({ status: 'passed', issues: [] })();
  };
  const response = await handleRequest(request(review), { env, fetcher, retryDelayMs: 0 });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { status: 'passed', issues: [] });
  assert.equal(calls, 2);
});

test('persistent provider errors stop after one retry and quota is not retried', async () => {
  for (const [status, expectedStatus, code, expectedCalls] of [[503, 503, 'provider_unavailable', 2], [504, 504, 'timeout', 2], [429, 503, 'quota', 1], [401, 503, 'provider_auth', 1]]) {
    let calls = 0;
    const fetcher = async () => { calls++; return provider({}, status)(); };
    const response = await handleRequest(request(review), { env, fetcher, retryDelayMs: 0 });
    assert.equal(response.status, expectedStatus);
    assert.deepEqual(await response.json(), { error: 'AI review currently unavailable.', code });
    assert.equal(calls, expectedCalls);
  }
});

test('network errors retry once and do not expose upstream details', async () => {
  let calls = 0;
  const fetcher = async () => {
    calls++;
    if (calls === 1) throw new TypeError('private network detail');
    return provider({ status: 'passed', issues: [] })();
  };
  const response = await handleRequest(request(review), { env, fetcher, retryDelayMs: 0 });
  assert.equal(response.status, 200);
  assert.equal(calls, 2);
  const failed = await handleRequest(request(review), { env, retryDelayMs: 0, fetcher: async () => { throw new TypeError('private network detail'); } });
  assert.equal(failed.status, 503);
  assert.deepEqual(await failed.json(), { error: 'AI review currently unavailable.', code: 'provider_unavailable' });
});

test('the provider deadline aborts a slow request without retrying it', async () => {
  let calls = 0;
  const fetcher = async (_url, init) => {
    calls++;
    await new Promise((_resolve, reject) => init.signal.addEventListener('abort', () => reject(new DOMException('private', 'AbortError')), { once: true }));
  };
  const response = await handleRequest(request(review), { env, fetcher, providerTimeoutMs: 10, retryDelayMs: 0 });
  assert.equal(response.status, 504);
  assert.deepEqual(await response.json(), { error: 'AI review currently unavailable.', code: 'timeout' });
  assert.equal(calls, 1);
});

test('review explicitly asks AI to flag same-day location conflicts', async () => {
  let sent;
  const conflict = { ...review, campaigns: [
    { id: 'C001', doctorId: 'D001', date: '2026-12-15', location: 'Thrissur', originalLocation: 'Thrissur', stationCode: 'TCR', status: 'verified', manual: false },
    { id: 'C002', doctorId: 'D001', date: '2026-12-15', location: 'Trivandrum', originalLocation: 'TVM', stationCode: 'TVC', status: 'verified', manual: false },
  ], validation: { status: 'FAILED', missingJourneys: 0, duplicateJourneys: 0, schedulingConflicts: 1, unresolvedLocations: 0, issues: [{ type: 'scheduling_conflict', doctorId: 'D001', date: '2026-12-15' }] } };
  const fetcher = async (_url, init) => {
    sent = JSON.parse(init.body);
    return provider({ status: 'warning', issues: [{ type: 'scheduling_conflict', doctorId: 'D001', date: '2026-12-15', description: 'The doctor is listed in two places on the same day.', suggestedAction: 'Confirm the location.', severity: 'high' }] })();
  };
  const response = await handleRequest(request(conflict), { env, fetcher });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).issues[0].type, 'scheduling_conflict');
  assert.ok(sent.systemInstruction.parts[0].text.includes('do not return passed with an empty list'));
  const payload = JSON.parse(sent.contents[0].parts[0].text);
  assert.equal(payload.validation.schedulingConflicts, 1);
  assert.ok(payload.rules.some((rule) => rule.includes('different campaign locations on the same date')));
});

test('a passed empty AI result is a warning when automatic validation found a conflict', async () => {
  const conflict = { ...review, validation: { status: 'FAILED', missingJourneys: 0, duplicateJourneys: 0, schedulingConflicts: 1, unresolvedLocations: 0, issues: [{ type: 'scheduling_conflict', doctorId: 'D001', date: '2026-12-10' }] } };
  const response = await handleRequest(request(conflict), { env, fetcher: provider({ status: 'passed', issues: [] }) });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { status: 'warning', issues: [] });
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
  const user = sent.contents[0].parts[0].text;
  assert.ok(!user.includes('Jane Doe'));
  assert.ok(!user.includes('9876543210'));
  assert.ok(user.includes('Thrisur'));
});


test('Gemini joins visible parts and ignores thought and non-text parts', async () => {
  const fetcher = async () => new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: 'private thought', thought: true }, { inlineData: { mimeType: 'text/plain', data: 'ignored' } }, { text: '{"status":"passed",' }, { text: '"issues":[]}' }] } }] }));
  const response = await handleRequest(request(review), { env, fetcher });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { status: 'passed', issues: [] });
});

test('Gemini blocked or empty candidates are safely unavailable', async () => {
  for (const envelope of [{ promptFeedback: { blockReason: 'SAFETY' } }, { candidates: [{ finishReason: 'SAFETY', content: { parts: [] } }] }]) {
    const response = await handleRequest(request(review), { env, fetcher: async () => new Response(JSON.stringify(envelope)) });
    assert.equal(response.status, 502);
    assert.equal((await response.json()).code, 'invalid_ai_response');
  }
});

test('configured auth is verified and rejected when the session is invalid', async () => {
  const configured = { get: (key) => key === 'SUPABASE_URL' ? 'https://example.test' : (key === 'SUPABASE_ANON_KEY' ? 'public' : (key === 'GEMINI_API_KEY' ? 'test-only' : undefined)) };
  const rejected = await handleRequest(request(understand), { env: configured, fetcher: async () => new Response('{}', { status: 401 }) });
  assert.equal(rejected.status, 401);
  assert.equal((await rejected.json()).code, 'auth');
  const publishable = { get: (key) => key === 'SUPABASE_URL' ? 'https://example.test' : (key === 'SUPABASE_PUBLISHABLE_KEY' ? 'public' : (key === 'GEMINI_API_KEY' ? 'test-only' : undefined)) };
  let authHeaders;
  const allowed = await handleRequest(request(understand), { env: publishable, fetcher: async (url, init) => {
    if (url.endsWith('/auth/v1/user')) { authHeaders = init.headers; return new Response('{}'); }
    return provider({ campaigns: [campaign()], warnings: [] })();
  } });
  assert.equal(allowed.status, 200);
  assert.equal(authHeaders.apikey, 'public');
});
