// Live bridge warnings, mounted inside the native ComposeForm (under the
// publish row) so every compose surface gets them: home inline, modal,
// replies. Dismissible orange pills; a dismissed warning stays hidden
// while its condition holds and re-arms once the condition clears (so a
// fresh overflow warns again). Thresholds come from the backend limits
// registry via the initial state — nothing hardcoded client-side.

import { useCallback, useEffect, useState } from 'react';

import { defineMessages, useIntl } from 'react-intl';

import CloseIcon from '@/material-icons/400-24px/close.svg?react';
import WarningIcon from '@/material-icons/400-24px/warning-fill.svg?react';
import { Icon } from 'mastodon/components/icon';
import { countableText } from 'mastodon/features/compose/util/counter';
import { useAppSelector } from 'mastodon/store';

import { epsilonBridges } from 'mastodon/epsilon/bridges';

const messages = defineMessages({
  dismiss: { id: 'epsilon.compose_warnings.dismiss', defaultMessage: 'Dismiss this warning' },
  truncatedX: { id: 'epsilon.compose_warnings.truncated_x', defaultMessage: 'Will be truncated on X ({count}/{max} characters)' },
  truncatedLinkedin: { id: 'epsilon.compose_warnings.truncated_linkedin', defaultMessage: 'Will be truncated on LinkedIn ({count}/{max} characters)' },
  imagesX: { id: 'epsilon.compose_warnings.images_x', defaultMessage: 'Only the first {max} images will go to X' },
  videoShortLinkedin: { id: 'epsilon.compose_warnings.video_short_linkedin', defaultMessage: 'Video shorter than {min} s: it will not be published on LinkedIn' },
  videoLongX: { id: 'epsilon.compose_warnings.video_long_x', defaultMessage: 'Video longer than {minutes} min: it will not be published on X' },
  pollMultiple: { id: 'epsilon.compose_warnings.poll_multiple', defaultMessage: 'Multiple-choice poll: sent as plain text on X and LinkedIn' },
  pollOptionsX: { id: 'epsilon.compose_warnings.poll_options_x', defaultMessage: 'Poll option over {chars} characters: sent as plain text on X' },
  pollOptionsLinkedin: { id: 'epsilon.compose_warnings.poll_options_linkedin', defaultMessage: 'Poll option over {chars} characters: sent as plain text on LinkedIn' },
});

// Dev-only visual preview: open any page with #eps-warnings in the URL
// to render every pill with sample values (stripped from prod builds).
const previewWarnings = () => [
  { id: 'truncated_x', message: messages.truncatedX, values: { count: 312, max: 280 } },
  { id: 'truncated_linkedin', message: messages.truncatedLinkedin, values: { count: 3120, max: 3000 } },
  { id: 'images_x', message: messages.imagesX, values: { max: 4 } },
  { id: 'video_short_linkedin', message: messages.videoShortLinkedin, values: { min: 3 } },
  { id: 'video_long_x', message: messages.videoLongX, values: { minutes: 20 } },
  { id: 'poll_multiple', message: messages.pollMultiple, values: {} },
  { id: 'poll_options_x', message: messages.pollOptionsX, values: { chars: 25 } },
  { id: 'poll_options_linkedin', message: messages.pollOptionsLinkedin, values: { chars: 30 } },
];

const previewMode = () =>
  process.env.NODE_ENV === 'development' && window.location.hash === '#eps-warnings';

const activeWarnings = (compose) => {
  if (previewMode()) return previewWarnings();
  if (!epsilonBridges) return [];

  const { x, linkedin, limits } = epsilonBridges;
  const xOn = x?.linked && x.sending;
  const liOn = linkedin?.linked && linkedin.sending;
  if (!xOn && !liOn) return [];

  const warnings = [];
  const length = countableText(compose.text).length;

  if (xOn && !x.premium && length > limits.x.text_max) {
    warnings.push({ id: 'truncated_x', message: messages.truncatedX, values: { count: length, max: limits.x.text_max } });
  }
  if (liOn && length > limits.linkedin.text_max) {
    warnings.push({ id: 'truncated_linkedin', message: messages.truncatedLinkedin, values: { count: length, max: limits.linkedin.text_max } });
  }

  const images = compose.media.count((item) => item.get('type') === 'image');
  if (xOn && images > limits.x.images_max) {
    warnings.push({ id: 'images_x', message: messages.imagesX, values: { max: limits.x.images_max } });
  }

  const video = compose.media.find((item) => item.get('type') === 'video' || item.get('type') === 'gifv');
  if (video) {
    const duration = video.getIn(['meta', 'original', 'duration']);
    if (liOn && duration && duration < limits.linkedin.video_min_duration) {
      warnings.push({ id: 'video_short_linkedin', message: messages.videoShortLinkedin, values: { min: limits.linkedin.video_min_duration } });
    }
    if (xOn && !x.premium && duration && duration > limits.x.video_max_duration) {
      warnings.push({ id: 'video_long_x', message: messages.videoLongX, values: { minutes: Math.round(limits.x.video_max_duration / 60) } });
    }
  }

  if (compose.poll) {
    if (compose.poll.get('multiple')) {
      warnings.push({ id: 'poll_multiple', message: messages.pollMultiple, values: {} });
    } else {
      const longest = Math.max(0, ...compose.poll.get('options').map((option) => option.length));
      if (xOn && longest > limits.x.poll_option_chars) {
        warnings.push({ id: 'poll_options_x', message: messages.pollOptionsX, values: { chars: limits.x.poll_option_chars } });
      }
      if (liOn && longest > limits.linkedin.poll_option_chars) {
        warnings.push({ id: 'poll_options_linkedin', message: messages.pollOptionsLinkedin, values: { chars: limits.linkedin.poll_option_chars } });
      }
    }
  }

  return warnings;
};

const EpsilonComposeWarnings = () => {
  const intl = useIntl();
  const text = useAppSelector((state) => state.compose.get('text'));
  const media = useAppSelector((state) => state.compose.get('media_attachments'));
  const poll = useAppSelector((state) => state.compose.get('poll'));
  const [dismissed, setDismissed] = useState(() => new Set());

  const warnings = activeWarnings({ text, media, poll });

  // Re-arm dismissed warnings once their condition clears.
  useEffect(() => {
    const current = new Set(warnings.map((warning) => warning.id));
    setDismissed((previous) => {
      const kept = new Set([...previous].filter((id) => current.has(id)));
      return kept.size === previous.size ? previous : kept;
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps -- ids derived from warnings
  }, [warnings.map((warning) => warning.id).join(',')]);

  const handleDismiss = useCallback((id) => {
    setDismissed((previous) => new Set(previous).add(id));
  }, []);

  const visible = warnings.filter((warning) => !dismissed.has(warning.id));
  if (visible.length === 0) return null;

  return (
    <div className='epsilon-compose-warnings' aria-live='polite'>
      {visible.map((warning) => (
        <span key={warning.id} className='epsilon-compose-warnings__pill'>
          <Icon id='warning' icon={WarningIcon} className='epsilon-compose-warnings__icon' />
          {intl.formatMessage(warning.message, warning.values)}
          <button
            type='button'
            className='epsilon-compose-warnings__close'
            aria-label={intl.formatMessage(messages.dismiss)}
            onClick={() => handleDismiss(warning.id)}
          >
            <Icon id='close' icon={CloseIcon} />
          </button>
        </span>
      ))}
    </div>
  );
};

export default EpsilonComposeWarnings;
