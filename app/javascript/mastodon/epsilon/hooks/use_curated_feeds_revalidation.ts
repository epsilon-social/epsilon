// Epsilon — keeps the curated feeds list fresh while the app stays open.
//
// No realtime channel: re-fetch when the tab/WebView returns to the
// foreground, plus a slow check while it stays visible. The slice only hits
// the network once the previous payload is older than its revalidate TTL,
// so mounting this in the always-on layout costs one cheap request every
// few minutes at most — enough for the unread dots to light up without a
// page reload.

import { useEffect } from 'react';

import { fetchEpsilonCuratedFeeds } from 'mastodon/epsilon/store/curated_feeds_slice';
import { useAppDispatch } from 'mastodon/store';

const CHECK_INTERVAL_MS = 60 * 1000;

export const useEpsilonCuratedFeedsRevalidation = () => {
  const dispatch = useAppDispatch();

  useEffect(() => {
    const revalidate = () => {
      if (document.visibilityState === 'visible') {
        void dispatch(fetchEpsilonCuratedFeeds({ revalidate: true }));
      }
    };

    document.addEventListener('visibilitychange', revalidate);
    const interval = setInterval(revalidate, CHECK_INTERVAL_MS);

    return () => {
      document.removeEventListener('visibilitychange', revalidate);
      clearInterval(interval);
    };
  }, [dispatch]);
};
