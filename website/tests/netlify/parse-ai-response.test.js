// parse-ai-response.test.js
// Tests for parsing Claude's search reply, including replies cut off by the token limit

process.env.SEARCH_INDEX_PATH = '/nonexistent/packages-search.json';
const { parseAIResponse } = require('../../netlify/functions/search');

beforeEach(() => {
  jest.spyOn(console, 'warn').mockImplementation(() => {});
  jest.spyOn(console, 'error').mockImplementation(() => {});
});
afterEach(() => jest.restoreAllMocks());

test('parses a complete JSON reply', () => {
  const r = parseAIResponse('{"packages": ["EpiEstim", "EpiNow2"], "terms": ["serial interval"]}');
  expect(r).toEqual({ packages: ['EpiEstim', 'EpiNow2'], terms: ['serial interval'], salvaged: false });
});

test('parses JSON wrapped in prose or a code fence', () => {
  const r = parseAIResponse('Here you go:\n```json\n{"packages": ["lme4"], "terms": []}\n```');
  expect(r.packages).toEqual(['lme4']);
  expect(r.salvaged).toBe(false);
});

test('recovers complete names when cut off inside the packages array', () => {
  const r = parseAIResponse('{"packages": ["EpiEstim", "coarseDataTools", "epipar');
  expect(r.packages).toEqual(['EpiEstim', 'coarseDataTools']);
  expect(r.terms).toEqual([]);
  expect(r.salvaged).toBe(true);
});

test('recovers packages and partial terms when cut off inside the terms array', () => {
  const r = parseAIResponse('{\n "packages": ["mice", "Amelia"],\n "terms": ["multiple imputation", "missing da');
  expect(r.packages).toEqual(['mice', 'Amelia']);
  expect(r.terms).toEqual(['multiple imputation']);
});

test('does not mix terms into packages when packages array is complete', () => {
  const r = parseAIResponse('{"packages": ["sf"], "terms": ["vector", "geometry"');
  expect(r.packages).toEqual(['sf']);
  expect(r.terms).toEqual(['vector', 'geometry']);
});

test('ignores non-string entries in valid JSON', () => {
  const r = parseAIResponse('{"packages": ["brms", 3, null], "terms": "not an array"}');
  expect(r.packages).toEqual(['brms']);
  expect(r.terms).toEqual([]);
});

test('returns empty lists for unusable replies', () => {
  expect(parseAIResponse('Sorry, I cannot help with that.').packages).toEqual([]);
  expect(parseAIResponse('').packages).toEqual([]);
  expect(parseAIResponse(undefined).terms).toEqual([]);
});

test('brackets inside a truncated term do not end the array early', () => {
  const r = parseAIResponse('{"packages": ["brms"], "terms": ["credible interval [0,1]", "posterior variance", "unfini');
  expect(r.packages).toEqual(['brms']);
  expect(r.terms).toEqual(['credible interval [0,1]', 'posterior variance']);
});

test('escaped quotes and backslashes in truncated strings are kept and unescaped', () => {
  const r = parseAIResponse('{"packages": ["a"], "terms": ["the \\"tidy\\" way", "C:\\\\path ]", "cut');
  expect(r.terms).toEqual(['the "tidy" way', 'C:\\path ]']);
});
