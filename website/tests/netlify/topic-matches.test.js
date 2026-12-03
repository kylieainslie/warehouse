/**
 * Tests for promoting packages literally about the searched topic
 */

const path = require('path');
process.env.SEARCH_INDEX_PATH = '/nonexistent';
const { topicMatches, interleaveTopics } = require(path.join(__dirname, '../../netlify/functions/search.js'));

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

describe('interleaveTopics', () => {
  test('puts topic matches between results, after the first', () => {
    expect(interleaveTopics(['spatstat', 'sf', 'leaflet', 'MASS'], ['ozcrime', 'ukpolice'], 2))
      .toEqual(['spatstat', 'ozcrime', 'sf', 'ukpolice', 'leaflet', 'MASS']);
  });

  test('uses at most `slots` topic matches and drops duplicates', () => {
    expect(interleaveTopics(['a', 'b', 'c'], ['b', 'x', 'y'], 2)).toEqual(['a', 'b', 'x', 'c']);
  });

  test('appends topic matches when there are few results', () => {
    expect(interleaveTopics([], ['ozcrime', 'ukpolice'], 2)).toEqual(['ozcrime', 'ukpolice']);
    expect(interleaveTopics(['spatstat'], ['ozcrime'], 2)).toEqual(['spatstat', 'ozcrime']);
  });

  test('no topic matches leaves results unchanged', () => {
    expect(interleaveTopics(['plotly', 'ggiraph'], [], 2)).toEqual(['plotly', 'ggiraph']);
  });
});
