// Epsilon — curated editorial feeds ("fils d'actu").
//
// Small RTK slice holding the published feeds list (hierarchy included),
// fetched once per session. Used by the sidebar, the public /discover page,
// the staff curation studio and the add-to-feed picker modal.

import { createSlice } from '@reduxjs/toolkit';

import { apiRequestGet } from 'mastodon/api';
import type { RootState } from 'mastodon/store';
import {
  createAppAsyncThunk,
  createAppSelector,
} from 'mastodon/store/typed_functions';

export interface ApiEpsilonCuratedFeed {
  id: string;
  slug: string;
  name: string;
  name_translations: Record<string, string>;
  description_translations: Record<string, string>;
  icon: string | null;
  // Non-published feeds are only ever served to staff curators (badged in
  // the UI as work-in-progress feeds).
  state: 'draft' | 'published' | 'archived';
  starts_at: string | null;
  ends_at: string | null;
  statuses_count: number;
  // Newest published item (newest across self and children for a parent) —
  // drives the per-device "new content" dot on the pills.
  latest_item_at: string | null;
  children?: ApiEpsilonCuratedFeed[];
}

type QueryStatus = 'idle' | 'loading' | 'ready' | 'error';

interface EpsilonCuratedFeedsState {
  feeds: ApiEpsilonCuratedFeed[];
  status: QueryStatus;
  fetchedAt: number | null;
}

const initialState: EpsilonCuratedFeedsState = {
  feeds: [],
  status: 'idle',
  fetchedAt: null,
};

// Minimum age of the list before a { revalidate: true } dispatch re-fetches
// it — keeps the unread dots reasonably fresh without a realtime channel.
// At 2 min, 1000 concurrently-visible clients cost ~8 light req/s.
const REVALIDATE_AFTER_MS = 2 * 60 * 1000;

export const fetchEpsilonCuratedFeeds = createAppAsyncThunk<
  ApiEpsilonCuratedFeed[],
  { revalidate?: boolean } | undefined
>(
  'epsilon/curatedFeeds/fetch',
  () => apiRequestGet<ApiEpsilonCuratedFeed[]>('v1/epsilon/curated_feeds'),
  {
    condition: (arg, { getState }) => {
      const { status, fetchedAt } = getState().epsilonCuratedFeeds;

      if (status === 'idle') {
        return true;
      }

      // Stale-while-revalidate: a ready list is silently re-fetched once it
      // is old enough; consumers keep rendering the previous payload.
      return (
        !!arg?.revalidate &&
        status === 'ready' &&
        fetchedAt !== null &&
        Date.now() - fetchedAt > REVALIDATE_AFTER_MS
      );
    },
  },
);

const epsilonCuratedFeedsSlice = createSlice({
  name: 'epsilonCuratedFeeds',
  initialState,
  reducers: {},
  extraReducers(builder) {
    builder
      .addCase(fetchEpsilonCuratedFeeds.pending, (state) => {
        state.status = 'loading';
      })
      .addCase(fetchEpsilonCuratedFeeds.fulfilled, (state, action) => {
        state.feeds = action.payload;
        state.status = 'ready';
        state.fetchedAt = Date.now();
      })
      .addCase(fetchEpsilonCuratedFeeds.rejected, (state) => {
        state.status = 'error';
      });
  },
});

export const selectEpsilonCuratedFeeds = (state: RootState) =>
  state.epsilonCuratedFeeds.feeds;

// Parents and children flattened in display order (parent first, then its
// children) — the shape used by the picker and the studio boards (staff
// tools must see EMPTY feeds too, to put the first post in).
export const selectEpsilonCuratedFeedsFlat = createAppSelector(
  [selectEpsilonCuratedFeeds],
  (feeds) => feeds.flatMap((feed) => [feed, ...(feed.children ?? [])]),
);

// Public surfaces (home pills, /discover tabs): feeds with something to
// show. An empty feed is never displayed to members/visitors. A parent
// aggregates its children, so it counts as non-empty as soon as any child
// has published content.
export const selectEpsilonCuratedFeedsWithContent = createAppSelector(
  [selectEpsilonCuratedFeeds],
  (feeds) =>
    feeds.flatMap((feed) => {
      const children = (feed.children ?? []).filter(
        (child) => child.statuses_count > 0,
      );
      const aggregated =
        feed.statuses_count +
        (feed.children ?? []).reduce(
          (sum, child) => sum + child.statuses_count,
          0,
        );

      return [...(aggregated > 0 ? [feed] : []), ...children];
    }),
);

export const epsilonCuratedFeeds = epsilonCuratedFeedsSlice.reducer;
