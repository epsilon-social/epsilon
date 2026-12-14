import PropTypes from 'prop-types';
import { defineMessages, useIntl, FormattedMessage } from 'react-intl';

import { Link } from 'react-router-dom';

import { Helmet } from '@unhead/react/helmet';

import Column from '@/mastodon/components/column';
import { CopyButton } from '@/mastodon/components/copy_button';

import { getColumnSkipLinkId } from '../../ui/components/skip_links';

// Child-safety contact is shown as selectable text with a copy action, never a
// mailto: link, so the mechanism stays inside the app (Google Play child safety
// standards: in-app feedback must not require leaving the app).
const CHILD_SAFETY_EMAIL = 'moderation@epsilon.social';
const SUPPORT_EMAIL = 'support@epsilon.social';

const messages = defineMessages({
  columnTitle: { id: 'epsilon.safety.title', defaultMessage: 'Help & Safety' },
  copy: { id: 'epsilon.safety.copy', defaultMessage: 'Copy' },
  copied: { id: 'epsilon.safety.copied', defaultMessage: 'Copied' },
});

const ContactEmail = ({ email }) => {
  const intl = useIntl();

  return (
    <div className='epsilon-safety__contact'>
      <span className='epsilon-safety__contact-email'>{email}</span>
      <CopyButton className='epsilon-safety__contact-copy' value={email}>
        {(copied) => (
          // The key swaps with the label so React remounts it, replaying the
          // fade-in each time it flips between Copy and Copied.
          <span
            className='epsilon-safety__copy-label'
            key={copied ? 'copied' : 'copy'}
          >
            {copied
              ? intl.formatMessage(messages.copied)
              : intl.formatMessage(messages.copy)}
          </span>
        )}
      </CopyButton>
    </div>
  );
};

ContactEmail.propTypes = {
  email: PropTypes.string.isRequired,
};

const EpsilonSafety = ({ multiColumn }) => {
  const intl = useIntl();

  return (
    <Column bindToDocument={!multiColumn} label={intl.formatMessage(messages.columnTitle)}>
      <div className='scrollable epsilon-safety' id={getColumnSkipLinkId(1)}>
        <header className='epsilon-safety__hero'>
          <h1 className='epsilon-safety__hero-title'>
            <FormattedMessage id='epsilon.safety.heading' defaultMessage='Help & Safety' />
          </h1>
          <p className='epsilon-safety__hero-lead'>
            <FormattedMessage
              id='epsilon.safety.lead'
              defaultMessage='Your safety comes first on Epsilon. Here is how to report a concern and how to reach our team.'
            />
          </p>
        </header>

        <section className='epsilon-safety__card'>
          <h2 className='epsilon-safety__card-title'>
            <FormattedMessage
              id='epsilon.safety.report.title'
              defaultMessage='Report a post or an account'
            />
          </h2>
          <p className='epsilon-safety__card-body'>
            <FormattedMessage
              id='epsilon.safety.report.intro'
              defaultMessage='To report a specific post or account, follow these steps. Everything happens inside the app, and our moderation team reviews every report within 24 hours.'
            />
          </p>
          <ol className='epsilon-safety__steps'>
            <li>
              <FormattedMessage
                id='epsilon.safety.report.step1'
                defaultMessage='Open the "…" menu on any post, or on a profile from the account page, and choose "Report".'
              />
            </li>
            <li>
              <FormattedMessage
                id='epsilon.safety.report.step2'
                defaultMessage='Choose "It violates the server rules", then select the relevant rule, for example "No sexual content involving minors, zero tolerance, reported to the authorities".'
              />
            </li>
            <li>
              <FormattedMessage
                id='epsilon.safety.report.step3'
                defaultMessage="Select which of the author's posts you want to include in the report."
              />
            </li>
            <li>
              <FormattedMessage
                id='epsilon.safety.report.step4'
                defaultMessage='Add anything else you want to tell us in the optional message field, then send the report.'
              />
            </li>
            <li>
              <FormattedMessage
                id='epsilon.safety.report.step5'
                defaultMessage='Finally, choose whether to mute the account, block it, or do nothing on your side. It is entirely up to you.'
              />
            </li>
          </ol>
        </section>

        <section className='epsilon-safety__card'>
          <h2 className='epsilon-safety__card-title'>
            <FormattedMessage
              id='epsilon.safety.child.title'
              defaultMessage='Child safety'
            />
          </h2>
          <p className='epsilon-safety__card-body'>
            <FormattedMessage
              id='epsilon.safety.child.body'
              defaultMessage='Epsilon has a zero-tolerance policy against child sexual abuse and exploitation (CSAE). Such content is strictly prohibited. We remove it, suspend the accounts responsible, and report it to the competent authorities.'
            />
          </p>
          <p className='epsilon-safety__card-label'>
            <FormattedMessage
              id='epsilon.safety.child.contact_label'
              defaultMessage='Child safety contact'
            />
          </p>
          <ContactEmail email={CHILD_SAFETY_EMAIL} />
          <p className='epsilon-safety__card-note'>
            <FormattedMessage
              id='epsilon.safety.child.standards'
              defaultMessage='Our full standards are published in our {terms}.'
              values={{
                terms: (
                  <Link to='/terms-of-service'>
                    <FormattedMessage
                      id='epsilon.safety.child.terms_link'
                      defaultMessage='terms of service'
                    />
                  </Link>
                ),
              }}
            />
          </p>
        </section>

        <section className='epsilon-safety__card'>
          <h2 className='epsilon-safety__card-title'>
            <FormattedMessage
              id='epsilon.safety.feedback.title'
              defaultMessage='Contact us or send feedback'
            />
          </h2>
          <p className='epsilon-safety__card-body'>
            <FormattedMessage
              id='epsilon.safety.feedback.body'
              defaultMessage='For any other concern, question or feedback, reach our team at the address below.'
            />
          </p>
          <ContactEmail email={SUPPORT_EMAIL} />
        </section>
      </div>

      <Helmet>
        <title>{intl.formatMessage(messages.columnTitle)}</title>
        <meta name='robots' content='all' />
      </Helmet>
    </Column>
  );
};

EpsilonSafety.propTypes = {
  multiColumn: PropTypes.bool,
};

export default EpsilonSafety;
