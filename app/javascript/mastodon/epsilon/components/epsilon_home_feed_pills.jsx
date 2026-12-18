// Epsilon — curated feed pills on top of the home column.
//
// [Home | Découverte | Monde | …] — data-driven from the published feeds
// list, so a feed created in the admin shows up without a deploy. Rendered
// by EpsilonLayout above the inline compose; the active pill swaps the home
// column body (route /home/:slug). The bar reuses the themed
// .account__section-headline pills — same brand-filled active state as the
// Explore tabs.

import { useCallback, useEffect, useRef, useState } from 'react';

import { useIntl, FormattedMessage } from 'react-intl';

import classNames from 'classnames';
import { NavLink } from 'react-router-dom';

import {
  useCuratedFeedsSeen,
  seedCuratedFeedsSeenBaseline,
  curatedFeedUnseenCount,
  formatUnseenCount,
} from 'mastodon/epsilon/hooks/use_curated_feeds_seen';
import { useHomeFeedLabel } from 'mastodon/epsilon/hooks/use_home_feed_label';
import { fetchEpsilonCuratedFeeds, selectEpsilonCuratedFeedsWithContent } from 'mastodon/epsilon/store/curated_feeds_slice';
import { categoryDisplayName } from 'mastodon/features/epsilon/category_names';
import { useAppDispatch, useAppSelector } from 'mastodon/store';

export const EpsilonHomeFeedPills = () => {
  const intl = useIntl();
  const homeLabel = useHomeFeedLabel();
  const dispatch = useAppDispatch();
  // Feeds with published content only — an empty feed never gets a pill,
  // and with zero non-empty feeds the whole bar disappears.
  const feeds = useAppSelector(selectEpsilonCuratedFeedsWithContent);
  const seen = useCuratedFeedsSeen();

  const barRef = useRef(null);
  const [fadeLeft, setFadeLeft] = useState(false);
  const [fadeRight, setFadeRight] = useState(false);

  const updateFades = useCallback(() => {
    const el = barRef.current;

    if (!el) {
      return;
    }

    const maxScroll = el.scrollWidth - el.clientWidth;
    setFadeLeft(el.scrollLeft > 2);
    setFadeRight(el.scrollLeft < maxScroll - 2);
  }, []);

  useEffect(() => {
    dispatch(fetchEpsilonCuratedFeeds());
  }, [dispatch]);

  // First load ever: baseline the current feeds as seen, so unread dots
  // only ever point at content published from now on.
  useEffect(() => {
    if (feeds.length > 0) {
      seedCuratedFeedsSeenBaseline(feeds);
    }
  }, [feeds]);

  useEffect(() => {
    const el = barRef.current;

    if (!el) {
      return undefined;
    }

    updateFades();
    const observer = new ResizeObserver(updateFades);
    observer.observe(el);
    el.addEventListener('scroll', updateFades, { passive: true });

    return () => {
      observer.disconnect();
      el.removeEventListener('scroll', updateFades);
    };
  }, [updateFades, feeds]);

  if (feeds.length === 0) {
    return null;
  }

  return (
    <div
      ref={barRef}
      className={classNames('account__section-headline epsilon-home-pills', {
        'epsilon-home-pills--fade-left': fadeLeft,
        'epsilon-home-pills--fade-right': fadeRight,
      })}
    >
      {/* data-text feeds the hidden bold ghost (CSS ::after) that reserves
          the active-state width — the row no longer shifts when the bold
          active pill is a few pixels wider. */}
      <NavLink exact to='/home'>
        <span className='epsilon-pill-label' data-text={homeLabel}>
          {homeLabel}
        </span>
      </NavLink>

      {feeds.map((feed) => {
        const label = categoryDisplayName(intl, feed);
        const unseenCount = curatedFeedUnseenCount(feed, seen);

        return (
          <NavLink key={feed.id} exact to={`/home/${feed.slug}`}>
            <span className='epsilon-pill-label' data-text={label}>
              {label}
            </span>
            {/* New items since this device last opened the feed; opening
                it marks it seen and unmounts the badge. */}
            {unseenCount > 0 && (
              <span className='epsilon-pill-badge' aria-hidden='true'>
                {formatUnseenCount(unseenCount)}
              </span>
            )}
            {/* Non-live feed: the API only serves it to staff curators. */}
            {feed.state === 'draft' && (
              <span className='epsilon-curated-feed-badge'>
                <FormattedMessage id='epsilon_curated.feed_state_badge' defaultMessage='Draft' />
              </span>
            )}
          </NavLink>
        );
      })}
    </div>
  );
};
