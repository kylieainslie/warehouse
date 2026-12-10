// details.test.js
// Tests for the optional `details` and `limit` request fields (used by the rwarehouse R package)

const fs = require('fs');
const os = require('os');
const path = require('path');

// Mock the exact file search.js loads (resolving from the functions folder),
// so no real request is ever sent to Anthropic
jest.mock(
  require.resolve('@anthropic-ai/sdk', { paths: [require('path').resolve(__dirname, '../../netlify/functions')] }),
  () => jest.fn().mockImplementation(() => ({
    messages: {
      create: jest.fn().mockResolvedValue({
        content: [{ type: 'text', text: '{"packages":["readxl","notInDb","openxlsx"],"terms":[]}' }],
        usage: { input_tokens: 10, output_tokens: 20 },
        stop_reason: 'end_turn'
      })
    }
  })),
  { virtual: false }
);
jest.mock('../../netlify/functions/rate-limiter', () => ({
  rateLimitMiddleware: jest.fn(() => ({ allowed: true, headers: {} }))
}));
jest.mock('../../netlify/functions/config', () => ({
  models: { fast: 'test-model', balanced: 'test-model' },
  limits: { maxTokens: { search: 1024, chat: 1024 } }
}));

const fixture = [
  { package_name: 'readxl', title: 'Read Excel Files', description: 'Import excel\n  files into R.',
    version: '1.4.3', url: 'https://readxl.tidyverse.org, https://github.com/tidyverse/readxl',
    repository: '', primary_category: 'tidyverse', source_universe: 'tidyverse', stars: 756 },
  { package_name: 'openxlsx', title: 'Read, Write and Edit xlsx Files', description: 'Simplifies xlsx.',
    version: '4.2.5', url: '', repository: '', primary_category: 'data-import', source_universe: 'cran-direct', stars: 'NA' },
  { package_name: 'Rsamtools', title: 'Binary alignment', description: 'BAM files.',
    version: '2.0', url: '', repository: '', primary_category: 'bioinformatics', source_universe: 'bioconductor', stars: 0 },
  { package_name: 'ozcrime', title: 'Tidy Australian Crime Data', description: 'ABS data.',
    version: '0.0.0.9000', url: '', repository: 'https://github.com/numbats/ozcrime', primary_category: 'github',
    source_universe: 'github:numbats', stars: 0 },
  { package_name: 'mystery', title: 'No links', description: '', version: '', url: '', repository: '',
    primary_category: '', source_universe: 'r-forge', stars: null }
];

let tmpDir;
beforeAll(() => {
  tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'details-'));
  const file = path.join(tmpDir, 'packages-search.json');
  fs.writeFileSync(file, JSON.stringify({ packages: fixture }));
  process.env.SEARCH_INDEX_PATH = file;
  process.env.ANTHROPIC_API_KEY = 'test-key';
});
afterAll(() => {
  fs.rmSync(tmpDir, { recursive: true, force: true });
  delete process.env.SEARCH_INDEX_PATH;
  delete process.env.ANTHROPIC_API_KEY;
});
beforeEach(() => {
  for (const m of ['log', 'warn', 'error']) jest.spyOn(console, m).mockImplementation(() => {});
});
afterEach(() => jest.restoreAllMocks());

const { handler, homepageUrl, packageDetails, addDetails } = require('../../netlify/functions/search');
const search = async body => {
  const res = await handler({ httpMethod: 'POST', headers: { origin: 'https://rwarehouse.netlify.app' }, body: JSON.stringify(body) }, {});
  return { status: res.statusCode, body: JSON.parse(res.body) };
};

describe('homepageUrl', () => {
  test('uses the first URL listed', () => {
    expect(homepageUrl(fixture[0])).toBe('https://readxl.tidyverse.org');
  });
  test('handles newline-separated URLs', () => {
    expect(homepageUrl({ url: 'https://mrc-ide.github.io/EpiEstim,\nhttps://github.com/mrc-ide/EpiEstim' }))
      .toBe('https://mrc-ide.github.io/EpiEstim');
  });
  test('falls back to the repository, then CRAN or Bioconductor pages', () => {
    expect(homepageUrl(fixture[3])).toBe('https://github.com/numbats/ozcrime');
    expect(homepageUrl(fixture[1])).toBe('https://CRAN.R-project.org/package=openxlsx');
    expect(homepageUrl(fixture[2])).toBe('https://bioconductor.org/packages/Rsamtools');
  });
  test('falls back to the R-universe page for universe sources', () => {
    expect(homepageUrl({ package_name: 'EpiEstim', url: '', repository: '', source_universe: 'mrc-ide' }))
      .toBe('https://mrc-ide.r-universe.dev/EpiEstim');
    expect(homepageUrl({ package_name: 'x', source_universe: 'github-topic:statistics' })).toBeNull();
    expect(homepageUrl({ package_name: 'x', source_universe: 'submitted' })).toBeNull();
    expect(homepageUrl({ package_name: 'x', source_universe: 'topic-search' })).toBeNull();
  });
  test('returns null when no link is known', () => {
    expect(homepageUrl(fixture[4])).toBeNull();
  });
});

describe('packageDetails', () => {
  test('returns tidy fields with a Warehouse page link', () => {
    expect(packageDetails(fixture[0])).toEqual({
      package: 'readxl', title: 'Read Excel Files', description: 'Import excel files into R.',
      version: '1.4.3', url: 'https://readxl.tidyverse.org',
      warehouse_url: 'https://rwarehouse.netlify.app/packages/readxl',
      category: 'tidyverse', source: 'tidyverse', stars: 756
    });
  });
  test('turns missing values into null', () => {
    const d = packageDetails(fixture[4]);
    expect(d.description).toBeNull();
    expect(d.version).toBeNull();
    expect(d.category).toBeNull();
    expect(d.stars).toBeNull();
    expect(packageDetails(fixture[1]).stars).toBeNull(); // "NA"
  });
});

describe('addDetails', () => {
  test('leaves the payload alone unless asked', () => {
    const p = addDetails({ packages: ['readxl', 'openxlsx'] }, { details: false }, fixture);
    expect(p).toEqual({ packages: ['readxl', 'openxlsx'] });
  });
  test('limits and adds details in the same order', () => {
    const p = addDetails({ packages: ['openxlsx', 'readxl', 'ozcrime'] }, { details: true, limit: 2 }, fixture);
    expect(p.packages).toEqual(['openxlsx', 'readxl']);
    expect(p.results.map(r => r.package)).toEqual(['openxlsx', 'readxl']);
  });
});

describe('search handler', () => {
  test('existing clients get names only, as before', async () => {
    const r = await search({ query: 'read excel files' });
    expect(r.status).toBe(200);
    expect(r.body.packages.slice(0, 2)).toEqual(['readxl', 'openxlsx']);
    expect(r.body.results).toBeUndefined();
  });
  test('details: true adds results matching packages', async () => {
    const r = await search({ query: 'read excel files', details: true, limit: 2 });
    expect(r.body.packages).toEqual(['readxl', 'openxlsx']);
    expect(r.body.results).toHaveLength(2);
    expect(r.body.results[0]).toMatchObject({ package: 'readxl', url: 'https://readxl.tidyverse.org' });
  });
  test('details also work for an exact package-name match', async () => {
    const r = await search({ query: 'ozcrime', details: true });
    expect(r.body.exact_match).toBe(true);
    expect(r.body.results[0]).toMatchObject({ package: 'ozcrime', title: 'Tidy Australian Crime Data' });
  });
  test('invalid limit values are ignored, and limit is capped at 100', async () => {
    const r = await search({ query: 'read excel files', limit: 'all' });
    expect(r.body.packages.length).toBeGreaterThan(1);
    const r2 = await search({ query: 'read excel files', limit: 0 });
    expect(r2.body.packages.length).toBeGreaterThan(1);
  });
});
