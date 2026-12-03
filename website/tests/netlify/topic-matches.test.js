/**
 * Tests for promoting packages literally about the searched topic
 */

const path = require('path');
process.env.SEARCH_INDEX_PATH = '/nonexistent';
const { topicMatches, fuseRankings } = require(path.join(__dirname, '../../netlify/functions/search.js'));

const packages = [
  { package_name: 'ozcrime', title: 'Tidy Australian Crime Data', description: 'Crime statistics.' },
  { package_name: 'ukpolice', title: 'Download Data on UK Police and Crime', description: 'Police API.' },
  { package_name: 'spatstat', title: 'Spatial Point Pattern Analysis', description: 'Used for crime hotspots.' },
  { package_name: 'plotly', title: 'Create Interactive Web Graphics', description: 'Interactive plots.' },
  { package_name: 'crimedata', title: 'Access Crime Data from the Open Crime Database', description: 'US crime.' },
  // Unrelated packages, so "crime" is rare enough to score like in the real index
  ...Array.from({ length: 40 }, (_, i) => ({
    package_name: `other${i}`, title: `Tools for task number ${i}`, description: 'Something else entirely.'
  })),
];

describe('topicMatches', () => {
  test('finds packages whose name or title covers the query', () => {
    const found = topicMatches(packages, 'crime');
    expect(found).toEqual(expect.arrayContaining(['ozcrime', 'ukpolice', 'crimedata']));
    // spatstat only mentions crime in its description
    expect(found).not.toContain('spatstat');
  });

  test('every word must be covered, ignoring filler words', () => {
    expect(topicMatches(packages, 'the crime data')).toEqual(expect.arrayContaining(['ozcrime', 'crimedata']));
    // Descriptive queries rarely match a whole title
    expect(topicMatches(packages, 'make interactive plots')).toEqual([]);
  });

  test('respects the limit and handles empty queries', () => {
    expect(topicMatches(packages, 'crime', 1)).toHaveLength(1);
    expect(topicMatches(packages, '')).toEqual([]);
    expect(topicMatches(packages, 'of the')).toEqual([]);
  });
});

describe('fuseRankings', () => {
  test("Claude's picks aren't automatically first", () => {
    // Claude suggests general tools; the topic matches are about crime
    const ai = ['spatstat', 'sf', 'leaflet', 'MASS', 'ozcrime'];
    const topics = ['crimedata', 'ozcrime', 'ukpolice'];
    const fused = fuseRankings([ai, topics]);
    // ozcrime is in both lists, so it beats everything in only one
    expect(fused[0]).toBe('ozcrime');
    // The top of each list ranks equally: crimedata sits beside spatstat
    expect(fused.slice(1, 3)).toEqual(expect.arrayContaining(['spatstat', 'crimedata']));
    // 3rd topic match ties with Claude's 3rd pick, and beats its 4th
    expect(fused.indexOf('ukpolice')).toBeLessThan(fused.indexOf('MASS'));
  });

  test('ties go to the tie-break ranking, not to the first list', () => {
    expect(fuseRankings([['a'], ['b']], 10, ['b', 'a'])).toEqual(['b', 'a']);
    // Without a tie-break ranking, the best single rank and then list order decide
    expect(fuseRankings([['a', 'b'], ['c']])).toEqual(['a', 'c', 'b']);
  });

  test('duplicates within a list count once, and limit is applied', () => {
    expect(fuseRankings([['a', 'a', 'b'], ['b']])).toEqual(['b', 'a']);
    expect(fuseRankings([['a', 'b', 'c']], 2)).toEqual(['a', 'b']);
  });

  test('empty input gives no results', () => {
    expect(fuseRankings([])).toEqual([]);
    expect(fuseRankings([[], []])).toEqual([]);
  });
});
