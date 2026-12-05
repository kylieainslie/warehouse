// ai-fallback.test.js
// Without Claude (no API key, or the request fails), search returns the
// keyword ranking for the query instead of an error

const fs = require('fs');
const os = require('os');
const path = require('path');

const mockCreate = jest.fn();
jest.mock(
  require.resolve('@anthropic-ai/sdk', { paths: [require('path').resolve(__dirname, '../../netlify/functions')] }),
  () => jest.fn().mockImplementation(() => ({ messages: { create: mockCreate } }))
);
jest.mock('../../netlify/functions/rate-limiter', () => ({
  rateLimitMiddleware: jest.fn(() => ({ allowed: true, headers: {} }))
}));
jest.mock('../../netlify/functions/config', () => ({
  models: { fast: 'test-model', balanced: 'test-model' },
  limits: { maxTokens: { search: 1024, chat: 1024 } }
}));

const fixture = [
  { package_name: 'ozcrime', title: 'Tidy Australian Crime Data', description: 'Crime statistics.' },
  { package_name: 'crimedata', title: 'Access Crime Data', description: 'US crime.' },
  { package_name: 'spatstat', title: 'Spatial Point Pattern Analysis', description: 'Point patterns.' },
  // Unrelated packages, so "crime" is rare enough to score like in the real index
  ...Array.from({ length: 40 }, (_, i) => ({
    package_name: `other${i}`, title: `Tools for task number ${i}`, description: 'Something else entirely.'
  }))
];

let tmpDir;
beforeAll(() => {
  tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fallback-'));
  const file = path.join(tmpDir, 'packages-search.json');
  fs.writeFileSync(file, JSON.stringify({ packages: fixture }));
  process.env.SEARCH_INDEX_PATH = file;
});
afterAll(() => {
  fs.rmSync(tmpDir, { recursive: true, force: true });
  delete process.env.SEARCH_INDEX_PATH;
  delete process.env.ANTHROPIC_API_KEY;
});
beforeEach(() => {
  mockCreate.mockReset();
  for (const m of ['log', 'warn', 'error']) jest.spyOn(console, m).mockImplementation(() => {});
});
afterEach(() => jest.restoreAllMocks());

const { handler } = require('../../netlify/functions/search');
const search = async body => {
  const res = await handler({ httpMethod: 'POST', headers: { origin: 'https://rwarehouse.netlify.app' }, body: JSON.stringify(body) }, {});
  return { status: res.statusCode, body: JSON.parse(res.body) };
};

describe('search without Claude', () => {
  test('a failed Claude request returns keyword results', async () => {
    process.env.ANTHROPIC_API_KEY = 'test-key';
    mockCreate.mockRejectedValue(new Error('overloaded'));
    const r = await search({ query: 'crime data' });
    expect(r.status).toBe(200);
    expect(r.body.ai_available).toBe(false);
    expect(r.body.packages.slice(0, 2)).toEqual(expect.arrayContaining(['ozcrime', 'crimedata']));
    expect(r.body.packages).not.toContain('spatstat');
  });

  test('a Claude request that times out returns keyword results', async () => {
    process.env.ANTHROPIC_API_KEY = 'test-key';
    // Stand in for the 10 s deadline: abort as soon as Claude is called
    const controller = new AbortController();
    const timeout = jest.spyOn(AbortSignal, 'timeout').mockReturnValue(controller.signal);
    mockCreate.mockImplementation((_, { signal }) => new Promise((_, reject) => {
      signal.addEventListener('abort', () => reject(new Error('Request was aborted.')));
      controller.abort();
    }));
    const r = await search({ query: 'crime data' });
    expect(timeout).toHaveBeenCalledWith(10000);
    expect(r.body.ai_available).toBe(false);
    expect(r.body.packages).toEqual(expect.arrayContaining(['ozcrime', 'crimedata']));
  });

  test('no API key returns keyword results without calling Claude', async () => {
    delete process.env.ANTHROPIC_API_KEY;
    const r = await search({ query: 'crime', details: true });
    expect(r.status).toBe(200);
    expect(r.body.ai_available).toBe(false);
    expect(mockCreate).not.toHaveBeenCalled();
    expect(r.body.results.map(x => x.package)).toEqual(expect.arrayContaining(['ozcrime', 'crimedata']));
  });

  test('a working Claude request is marked as AI search', async () => {
    process.env.ANTHROPIC_API_KEY = 'test-key';
    mockCreate.mockResolvedValue({
      content: [{ type: 'text', text: '{"packages":["spatstat"],"terms":[]}' }],
      usage: { input_tokens: 1, output_tokens: 1 },
      stop_reason: 'end_turn'
    });
    const r = await search({ query: 'crime' });
    expect(r.body.ai_available).toBe(true);
    expect(r.body.packages).toContain('spatstat');
    // The request has a deadline, so a slow reply falls back to keywords
    expect(mockCreate.mock.calls[0][1].signal).toBeInstanceOf(AbortSignal);
  });
});
