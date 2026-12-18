// Epsilon — per-device "seen" memory behind the curated feed unread badges.
//
// localStorage map of slug -> { at, count } captured on the last visit,
// read through useSyncExternalStore so every pill bar re-renders when a
// feed is marked seen (same localStorage pattern as the collapsible
// announcements). Per-browser by design: the badge is a discovery nudge,
// not a cross-device read marker — a sidecar markers table can replace
// this storage later without touching the consumers.
//
// The badge number is the delta between the feed's current total of
// published items and the total at the last visit — an approximation (an
// item removed then another added nets zero), with latest_item_at as the
// reliable "something new" trigger. An exact count would need per-client
// server queries, which would defeat the cached, identical-for-everyone
// payload.

import { useSyncExternalStore } from 'react';

import type { ApiEpsilonCuratedFeed } from 'mastodon/epsilon/store/curated_feeds_slice';
import { selectEpsilonCuratedFeedsWithContent } from 'mastodon/epsilon/store/curated_feeds_slice';
import { useAppSelector } from 'mastodon/store';

const STORAGE_KEY = 'epsilon:curated-feeds-seen';
const CHANGE_EVENT = 'epsilon:curated-feeds-seen';

export interface CuratedFeedSeenEntry {
  at: string;
  count: number;
}

export type CuratedFeedsSeenMap = Record<string, CuratedFeedSeenEntry>;

const EMPTY_RAW = '{}';

// localStorage can throw (private browsing, storage disabled): degrade to
// "nothing ever seen" reads and no-op writes — badges just stay visible.
const readRaw = (): string => {
  try {
    return localStorage.getItem(STORAGE_KEY) ?? EMPTY_RAW;
  } catch {
    return EMPTY_RAW;
  }
};

const writeMap = (map: CuratedFeedsSeenMap) => {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(map));
  } catch {
    // Ignored — see readRaw.
  }
  window.dispatchEvent(new Event(CHANGE_EVENT));
};

// useSyncExternalStore requires a stable snapshot reference while the
// underlying raw string is unchanged.
let cachedRaw: string | null = null;
let cachedMap: CuratedFeedsSeenMap = {};

const getSeenMap = (): CuratedFeedsSeenMap => {
  const raw = readRaw();

  if (raw !== cachedRaw) {
    cachedRaw = raw;

    try {
      cachedMap = JSON.parse(raw) as CuratedFeedsSeenMap;
    } catch {
      cachedMap = {};
    }
  }

  return cachedMap;
};

// Early dev devices stored a bare ISO string per slug; treat it as a visit
// with an unknown baseline count.
const normalizeEntry = (
  entry: CuratedFeedSeenEntry | string | undefined,
): CuratedFeedSeenEntry | undefined => {
  if (entry === undefined) {
    return undefined;
  }

  if (typeof entry === 'string') {
    return { at: entry, count: 0 };
  }

  return entry;
};

const subscribe = (callback: () => void) => {
  window.addEventListener(CHANGE_EVENT, callback);
  // Cross-tab updates (the same feed read in another tab clears the badge).
  window.addEventListener('storage', callback);

  return () => {
    window.removeEventListener(CHANGE_EVENT, callback);
    window.removeEventListener('storage', callback);
  };
};

export const useCuratedFeedsSeen = (): CuratedFeedsSeenMap =>
  useSyncExternalStore(subscribe, getSeenMap);

// A parent feed aggregates its children's content, so its badge counts them.
export const curatedFeedTotalCount = (feed: ApiEpsilonCuratedFeed): number =>
  feed.statuses_count +
  (feed.children ?? []).reduce((sum, child) => sum + child.statuses_count, 0);

// `count` is the feed's current total at visit time; it can be unknown when
// the timeline mounts before the feeds list has loaded — the caller then
// re-marks once the list is in (we keep the previous baseline meanwhile).
export const markCuratedFeedSeen = (slug: string, count?: number) => {
  const previous = normalizeEntry(getSeenMap()[slug]);

  writeMap({
    ...getSeenMap(),
    [slug]: {
      at: new Date().toISOString(),
      count: count ?? previous?.count ?? 0,
    },
  });
};

// First contact (nothing stored yet): baseline every known feed as seen so
// the rollout does not badge every pill at once — badges only appear for
// content published after this point.
export const seedCuratedFeedsSeenBaseline = (
  feeds: ApiEpsilonCuratedFeed[],
) => {
  try {
    if (localStorage.getItem(STORAGE_KEY) !== null) {
      return;
    }
  } catch {
    return;
  }

  const now = new Date().toISOString();

  writeMap(
    Object.fromEntries(
      feeds.map((feed) => [
        feed.slug,
        { at: now, count: curatedFeedTotalCount(feed) },
      ]),
    ),
  );
};

export const curatedFeedHasUnseen = (
  feed: ApiEpsilonCuratedFeed,
  seen: CuratedFeedsSeenMap,
): boolean => {
  if (!feed.latest_item_at) {
    return false;
  }

  const entry = normalizeEntry(seen[feed.slug]);

  if (!entry) {
    return true;
  }

  return Date.parse(feed.latest_item_at) > Date.parse(entry.at);
};

// Number for the pill badge: total-count delta since the last visit,
// floored at 1 while latest_item_at says something IS new (removals can
// shrink the delta to zero without making the new item any less new).
export const curatedFeedUnseenCount = (
  feed: ApiEpsilonCuratedFeed,
  seen: CuratedFeedsSeenMap,
): number => {
  if (!curatedFeedHasUnseen(feed, seen)) {
    return 0;
  }

  const entry = normalizeEntry(seen[feed.slug]);

  return Math.max(curatedFeedTotalCount(feed) - (entry?.count ?? 0), 1);
};

export const formatUnseenCount = (count: number): string =>
  count > 99 ? '99+' : `${count}`;

// Aggregate flag for navigation surfaces (sidebar, bottom navbar): any
// curated feed with content newer than this device's last visit.
export const useCuratedFeedsHaveUnseen = (): boolean => {
  const feeds = useAppSelector(selectEpsilonCuratedFeedsWithContent);
  const seen = useCuratedFeedsSeen();

  return feeds.some((feed) => curatedFeedHasUnseen(feed, seen));
};
