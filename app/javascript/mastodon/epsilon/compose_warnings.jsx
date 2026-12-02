// Live compose warnings for the bridges: tell the author BEFORE posting
// what each linked platform will change (truncation, dropped images,
// video bounds, poll fallbacks). Data comes from the backend limits
// registry via the initial state — nothing is hardcoded here.

import { useAppSelector } from 'mastodon/store';

import { defineMessages, useIntl } from 'react-intl';

import { countableText } from 'mastodon/features/compose/util/counter';

import { epsilonBridges } from 'mastodon/epsilon/bridges';

const messages = defineMessages({
  truncatedX: { id: 'epsilon.compose_warnings.truncated_x', defaultMessage: 'Will be truncated on X ({count}/{max} characters)' },
  truncatedLinkedin: { id: 'epsilon.compose_warnings.truncated_linkedin', defaultMessage: 'Will be truncated on LinkedIn ({count}/{max} characters)' },
  imagesX: { id: 'epsilon.compose_warnings.images_x', defaultMessage: 'Only the first {max} images will go to X' },
  videoShortLinkedin: { id: 'epsilon.compose_warnings.video_short_linkedin', defaultMessage: 'Video shorter than {min} s: it will not be published on LinkedIn' },
  videoLongX: { id: 'epsilon.compose_warnings.video_long_x', defaultMessage: 'Video longer than {minutes} min: it will not be published on X' },
  pollMultiple: { id: 'epsilon.compose_warnings.poll_multiple', defaultMessage: 'Multiple-choice poll: sent as plain text on X and LinkedIn' },
  pollOptionsX: { id: 'epsilon.compose_warnings.poll_options_x', defaultMessage: 'Poll option over {chars} characters: sent as plain text on X' },
  pollOptionsLinkedin: { id: 'epsilon.compose_warnings.poll_options_linkedin', defaultMessage: 'Poll option over {chars} characters: sent as plain text on LinkedIn' },
});

const EpsilonComposeWarnings = () => {
  const intl = useIntl();
  const text = useAppSelector((state) => state.compose.get('text'));
  const media = useAppSelector((state) => state.compose.get('media_attachments'));
  const poll = useAppSelector((state) => state.compose.get('poll'));

  if (!epsilonBridges) return null;

  const { x, linkedin, limits } = epsilonBridges;
  const xOn = x?.linked && x.sending;
  const liOn = linkedin?.linked && linkedin.sending;
  if (!xOn && !liOn) return null;

  const warnings = [];
  const length = countableText(text).length;

  if (xOn && !x.premium && length > limits.x.text_max) {
    warnings.push(intl.formatMessage(messages.truncatedX, { count: length, max: limits.x.text_max }));
  }
  if (liOn && length > limits.linkedin.text_max) {
    warnings.push(intl.formatMessage(messages.truncatedLinkedin, { count: length, max: limits.linkedin.text_max }));
  }

  const images = media.count((item) => item.get('type') === 'image');
  if (xOn && images > limits.x.images_max) {
    warnings.push(intl.formatMessage(messages.imagesX, { max: limits.x.images_max }));
  }

  const video = media.find((item) => item.get('type') === 'video' || item.get('type') === 'gifv');
  if (video) {
    const duration = video.getIn(['meta', 'original', 'duration']);
    if (liOn && duration && duration < limits.linkedin.video_min_duration) {
      warnings.push(intl.formatMessage(messages.videoShortLinkedin, { min: limits.linkedin.video_min_duration }));
    }
    if (xOn && !x.premium && duration && duration > limits.x.video_max_duration) {
      warnings.push(intl.formatMessage(messages.videoLongX, { minutes: Math.round(limits.x.video_max_duration / 60) }));
    }
  }

  if (poll) {
    if (poll.get('multiple')) {
      warnings.push(intl.formatMessage(messages.pollMultiple));
    } else {
      const longest = Math.max(0, ...poll.get('options').map((option) => option.length));
      if (xOn && longest > limits.x.poll_option_chars) {
        warnings.push(intl.formatMessage(messages.pollOptionsX, { chars: limits.x.poll_option_chars }));
      }
      if (liOn && longest > limits.linkedin.poll_option_chars) {
        warnings.push(intl.formatMessage(messages.pollOptionsLinkedin, { chars: limits.linkedin.poll_option_chars }));
      }
    }
  }

  if (warnings.length === 0) return null;

  return (
    <ul className='epsilon-compose-warnings'>
      {warnings.map((warning) => (
        <li key={warning}>{warning}</li>
      ))}
    </ul>
  );
};

export default EpsilonComposeWarnings;
