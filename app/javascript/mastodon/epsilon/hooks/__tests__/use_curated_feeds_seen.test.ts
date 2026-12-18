// @vitest-environment jsdom
//
// The unread-badge memory is a plain localStorage map (slug -> last visit
// { at, count }). These tests pin down the pure logic: unseen comparison,
// the count delta behind the badge number, marking a feed seen, and the
// first-contact baseline that prevents badging every pill at rollout.
// localStorage is stubbed in-memory: recent Node versions shadow jsdom's
// Storage with a broken built-in (no backing file -> no methods), and the
// stub keeps the suite independent from the Node version anyway.

import type { ApiEpsilonCuratedFeed } from 'mastodon/epsilon/store/curated_feeds_slice';

import type { CuratedFeedsSeenMap } from '../use_curated_feeds_seen';
import {
  curatedFeedHasUnseen,
  curatedFeedUnseenCount,
  formatUnseenCount,
  markCuratedFeedSeen,
  seedCuratedFeedsSeenBaseline,
} from '../use_curated_feeds_seen';

const STORAGE_KEY = 'epsilon:curated-feeds-seen';

const backing = new Map<string, string>();

beforeAll(() => {
  vi.stubGlobal('localStorage', {
    getItem: (key: string) => backing.get(key) ?? null,
    setItem: (key: string, value: string) => {
      backing.set(key, value);
    },
    removeItem: (key: string) => {
      backing.delete(key);
    },
    clear: () => {
      backing.clear();
    },
  });
});

afterAll(() => {
  vi.unstubAllGlobals();
});

beforeEach(() => {
  backing.clear();
});

const feed = (
  slug: string,
  latestItemAt: string | null,
  statusesCount = 0,
  children: ApiEpsilonCuratedFeed[] = [],
): ApiEpsilonCuratedFeed =>
  ({
    slug,
    latest_item_at: latestItemAt,
    statuses_count: statusesCount,
    children,
  }) as ApiEpsilonCuratedFeed;

const storedMap = (): CuratedFeedsSeenMap =>
  JSON.parse(backing.get(STORAGE_KEY) ?? '{}') as CuratedFeedsSeenMap;

describe('curatedFeedHasUnseen', () => {
  it('is false for a feed without content', () => {
    expect(curatedFeedHasUnseen(feed('discover', null), {})).toBe(false);
  });

  it('is true for a feed never visited on this device', () => {
    expect(
      curatedFeedHasUnseen(feed('discover', '2026-12-17T10:00:00Z'), {}),
    ).toBe(true);
  });

  it('compares the newest item against the last visit', () => {
    const withContent = feed('discover', '2026-12-17T10:00:00Z');

    expect(
      curatedFeedHasUnseen(withContent, {
        discover: { at: '2026-12-17T09:00:00Z', count: 1 },
      }),
    ).toBe(true);
    expect(
      curatedFeedHasUnseen(withContent, {
        discover: { at: '2026-12-17T11:00:00Z', count: 1 },
      }),
    ).toBe(false);
  });

  it('clears once the feed is marked seen', () => {
    const withContent = feed('discover', '2026-12-17T10:00:00Z');

    markCuratedFeedSeen('discover', 3);

    expect(curatedFeedHasUnseen(withContent, storedMap())).toBe(false);
  });
});

describe('curatedFeedUnseenCount', () => {
  it('is the total-count delta since the last visit', () => {
    const fresh = feed('discover', '2026-12-17T10:00:00Z', 7);

    expect(
      curatedFeedUnseenCount(fresh, {
        discover: { at: '2026-12-17T09:00:00Z', count: 4 },
      }),
    ).toBe(3);
  });

  it('counts the children of a parent feed', () => {
    const parent = feed('discover', '2026-12-17T10:00:00Z', 2, [
      feed('world', '2026-12-17T10:00:00Z', 5),
    ]);

    expect(
      curatedFeedUnseenCount(parent, {
        discover: { at: '2026-12-17T09:00:00Z', count: 4 },
      }),
    ).toBe(3);
  });

  it('floors at 1 when something is new but removals ate the delta', () => {
    // 1 removed + 1 added: same total, yet latest_item_at moved forward.
    const churned = feed('discover', '2026-12-17T10:00:00Z', 4);

    expect(
      curatedFeedUnseenCount(churned, {
        discover: { at: '2026-12-17T09:00:00Z', count: 4 },
      }),
    ).toBe(1);
  });

  it('is zero when nothing is new, whatever the counts say', () => {
    const stale = feed('discover', '2026-12-17T08:00:00Z', 9);

    expect(
      curatedFeedUnseenCount(stale, {
        discover: { at: '2026-12-17T09:00:00Z', count: 4 },
      }),
    ).toBe(0);
  });
});

describe('formatUnseenCount', () => {
  it('caps the display at 99+', () => {
    expect(formatUnseenCount(3)).toBe('3');
    expect(formatUnseenCount(99)).toBe('99');
    expect(formatUnseenCount(100)).toBe('99+');
  });
});

describe('markCuratedFeedSeen', () => {
  it('keeps the previous count baseline when called before the list loads', () => {
    markCuratedFeedSeen('discover', 5);
    markCuratedFeedSeen('discover', undefined);

    expect(storedMap().discover?.count).toBe(5);
  });
});

describe('seedCuratedFeedsSeenBaseline', () => {
  it('baselines every feed as seen with its current count', () => {
    seedCuratedFeedsSeenBaseline([
      feed('discover', '2026-12-17T10:00:00Z', 4),
      feed('world', null),
    ]);

    expect(Object.keys(storedMap())).toEqual(['discover', 'world']);
    expect(storedMap().discover?.count).toBe(4);
    expect(
      curatedFeedHasUnseen(
        feed('discover', '2026-12-17T10:00:00Z', 4),
        storedMap(),
      ),
    ).toBe(false);
  });

  it('never overwrites an existing map', () => {
    markCuratedFeedSeen('discover', 1);
    const before = storedMap();

    seedCuratedFeedsSeenBaseline([feed('world', '2026-12-17T10:00:00Z', 2)]);

    expect(storedMap()).toEqual(before);
    // The unseeded feed keeps its badge: it is genuinely newer than any
    // visit, and every one of its items is unseen.
    expect(
      curatedFeedUnseenCount(
        feed('world', '2026-12-17T10:00:00Z', 2),
        storedMap(),
      ),
    ).toBe(2);
  });
});
