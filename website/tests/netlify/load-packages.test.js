// load-packages.test.js
// Tests for loading the search index: bundled file first, download as fallback

const fs = require('fs');
const os = require('os');
const path = require('path');

const mockPackages = [
  { package_name: 'EpiEstim', title: 'Estimate time varying reproduction numbers' },
  { package_name: 'ggplot2', title: 'Create elegant data visualisations' }
];

let tmpDir;

beforeEach(() => {
  jest.resetModules();
  tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'warehouse-search-'));
  global.fetch = jest.fn().mockResolvedValue({
    ok: true,
    json: () => Promise.resolve({ packages: [{ package_name: 'fromFetch' }] })
  });
  jest.spyOn(console, 'log').mockImplementation(() => {});
  jest.spyOn(console, 'error').mockImplementation(() => {});
});

afterEach(() => {
  delete process.env.SEARCH_INDEX_PATH;
  fs.rmSync(tmpDir, { recursive: true, force: true });
  jest.restoreAllMocks();
});

test('reads the bundled index without downloading it', async () => {
  const file = path.join(tmpDir, 'packages-search.json');
  fs.writeFileSync(file, JSON.stringify({ packages: mockPackages }));
  process.env.SEARCH_INDEX_PATH = file;

  const { loadPackages } = require('../../netlify/functions/search');
  const packages = await loadPackages();

  expect(packages.map(p => p.package_name)).toEqual(['EpiEstim', 'ggplot2']);
  expect(global.fetch).not.toHaveBeenCalled();
});

test('accepts a bare array as the bundled index', async () => {
  const file = path.join(tmpDir, 'packages-search.json');
  fs.writeFileSync(file, JSON.stringify(mockPackages));
  process.env.SEARCH_INDEX_PATH = file;

  const { loadPackages } = require('../../netlify/functions/search');
  expect(await loadPackages()).toHaveLength(2);
});

test('downloads the index when no bundled file exists', async () => {
  process.env.SEARCH_INDEX_PATH = path.join(tmpDir, 'missing.json');

  const { loadPackages } = require('../../netlify/functions/search');
  const packages = await loadPackages();

  expect(packages).toEqual([{ package_name: 'fromFetch' }]);
  expect(global.fetch).toHaveBeenCalledTimes(1);
});

test.each([
  ['corrupt', '{"packages": ['],
  ['empty', JSON.stringify({ packages: [] })]
])('downloads the index when the bundled file is %s', async (_label, contents) => {
  const file = path.join(tmpDir, 'packages-search.json');
  fs.writeFileSync(file, contents);
  process.env.SEARCH_INDEX_PATH = file;

  const { loadPackages } = require('../../netlify/functions/search');
  expect(await loadPackages()).toEqual([{ package_name: 'fromFetch' }]);
  expect(global.fetch).toHaveBeenCalledTimes(1);
});

test('caches the index for later calls', async () => {
  const file = path.join(tmpDir, 'packages-search.json');
  fs.writeFileSync(file, JSON.stringify({ packages: mockPackages }));
  process.env.SEARCH_INDEX_PATH = file;

  const { loadPackages } = require('../../netlify/functions/search');
  const first = await loadPackages();
  fs.rmSync(file);
  expect(await loadPackages()).toBe(first);
});

test('looks for the bundled index next to the site data by default', () => {
  const { localIndexPaths } = require('../../netlify/functions/search');
  const expected = path.resolve(__dirname, '../../data/packages-search.json');
  expect(localIndexPaths()).toContain(expected);
});
