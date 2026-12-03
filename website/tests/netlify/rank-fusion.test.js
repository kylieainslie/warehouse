/**
 * Tests for reciprocal rank fusion of search rankings
 */

const path = require('path');
process.env.SEARCH_INDEX_PATH = '/nonexistent';
const { fuseRankings } = require(path.join(__dirname, '../../netlify/functions/search.js'));

describe('fuseRankings', () => {
  test('packages ranked well in several lists come first', () => {
    const direct = ['crimedata', 'ozcrime', 'ukpolice'];
    const ai = ['spatstat', 'crimedata', 'sf'];
    const expanded = ['hotspot', 'spatstat', 'crimedata'];
    const fused = fuseRankings([direct, ai, expanded]);
    // crimedata is in all three lists, spatstat in two
    expect(fused.slice(0, 2)).toEqual(['crimedata', 'spatstat']);
  });

  test('no single list pushes the others down', () => {
    // Previously every AI suggestion came before any keyword match
    const direct = ['ozcrime', 'ukpolice'];
    const ai = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];
    const fused = fuseRankings([direct, ai, []]);
    expect(fused.indexOf('ozcrime')).toBeLessThan(2);
    expect(fused.indexOf('ukpolice')).toBeLessThan(4);
  });

  test('ties keep the best single rank first', () => {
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
