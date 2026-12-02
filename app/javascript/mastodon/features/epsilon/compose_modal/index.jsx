import { createContext, useContext, useState, useCallback, useEffect, useRef } from 'react';

import PropTypes from 'prop-types';

import classNames from 'classnames';

import { defineMessages, useIntl } from 'react-intl';

import { useLocation, useHistory } from 'react-router-dom';

import CloseIcon from '@/material-icons/400-24px/close.svg?react';
import { resetCompose, mountCompose, unmountCompose } from 'mastodon/actions/compose';
import { Icon } from 'mastodon/components/icon';
import ComposeFormContainer from 'mastodon/features/compose/containers/compose_form_container';

import EpsilonComposeWarnings from 'mastodon/epsilon/compose_warnings';
import { emitWebOverlay } from 'mastodon/features/epsilon/native_bridge/emit';
import { useAppSelector, useAppDispatch } from 'mastodon/store';

const messages = defineMessages({
  close: { id: 'lightbox.close', defaultMessage: 'Close' },
});

const EpsilonComposeContext = createContext({
  open: false,
  openCompose: () => {},
  closeCompose: () => {},
  setInlineReplyActive: () => {},
});

export const useEpsilonCompose = () => useContext(EpsilonComposeContext);

const EpsilonComposeOverlay = ({ onClose, concealed }) => {
  const intl = useIntl();

  const handleContentClick = useCallback((e) => {
    e.stopPropagation();
  }, []);

  const handleCloseClick = useCallback((e) => {
    e.stopPropagation();
    onClose();
  }, [onClose]);

  return (
    <div
      className={classNames('epsilon-compose-overlay', {
        'epsilon-compose-overlay--concealed': concealed,
      })}
      onClick={onClose}
    >
      <button
        type='button'
        className='epsilon-compose-overlay__close'
        aria-label={intl.formatMessage(messages.close)}
        onClick={handleCloseClick}
      >
        <Icon id='close' icon={CloseIcon} />
      </button>

      <div
        className='epsilon-compose-overlay__content'
        role='dialog'
        onClick={handleContentClick}
      >
        <ComposeFormContainer singleColumn />
        <EpsilonComposeWarnings />
      </div>
    </div>
  );
};

EpsilonComposeOverlay.propTypes = {
  onClose: PropTypes.func.isRequired,
  concealed: PropTypes.bool,
};

export const EpsilonComposeProvider = ({ children }) => {
  const [open, setOpen] = useState(false);
  const location = useLocation();
  const history = useHistory();
  const dispatch = useAppDispatch();
  const prevPath = useRef(location.pathname);

  const hasNativeModal = useAppSelector(
    (state) => state.modal.get('stack').size > 0,
  );

  const inReplyTo = useAppSelector((state) => state.compose.get('in_reply_to'));
  const quotedStatusId = useAppSelector((state) =>
    state.compose.get('quoted_status_id'),
  );
  const focusDate = useAppSelector((state) => state.compose.get('focusDate'));
  const prevReply = useRef(inReplyTo);
  const prevQuote = useRef(quotedStatusId);
  const prevFocus = useRef(focusDate);

  // When an inline reply box (e.g. under a detailed status) is active, it owns
  // replies to its OWN status; the overlay must NOT pop open for those. Replies
  // to any OTHER status (thread descendants) still open the modal. The box
  // registers its status id so we can tell the two apart.
  const inlineReplyActiveRef = useRef(false);
  const inlineOwnedIdRef = useRef(null);
  const setInlineReplyActive = useCallback((idOrFalse) => {
    inlineOwnedIdRef.current = idOrFalse || null;
    inlineReplyActiveRef.current = !!idOrFalse;
  }, []);

  useEffect(() => {
    dispatch(mountCompose());
    return () => {
      dispatch(unmountCompose());
    };
  }, [dispatch]);

  const replyStateRef = useRef({ inReplyTo, quotedStatusId });
  replyStateRef.current = { inReplyTo, quotedStatusId };

  useEffect(() => {
    const focusBumped = focusDate !== prevFocus.current;
    const startedReply =
      inReplyTo && inReplyTo !== prevReply.current && focusBumped;
    const startedQuote = quotedStatusId && quotedStatusId !== prevQuote.current;
    prevReply.current = inReplyTo;
    prevQuote.current = quotedStatusId;
    prevFocus.current = focusDate;

    // A reply targeting the inline box's own status stays inline; any other
    // reply (thread descendant) opens the modal. Quotes keep prior behavior.
    const inlineOwnsReply = inReplyTo && inReplyTo === inlineOwnedIdRef.current;
    if (startedReply && !inlineOwnsReply) {
      setOpen(true);
    } else if (startedQuote && !inlineReplyActiveRef.current) {
      setOpen(true);
    }
  }, [inReplyTo, quotedStatusId, focusDate]);

  // "Mention" / "Privately mention" set the composer text but don't change
  // in_reply_to or quoted_status_id, so the effect above never fires for them.
  // The compose actions broadcast this event; open the modal on demand.
  useEffect(() => {
    const handleOpenRequest = () => {
      if (!inlineReplyActiveRef.current) {
        setOpen(true);
      }
    };

    window.addEventListener('epsilon:open-compose', handleOpenRequest);
    return () =>
      window.removeEventListener('epsilon:open-compose', handleOpenRequest);
  }, []);

  const isSubmitting = useAppSelector((state) =>
    state.compose.get('is_submitting'),
  );
  const composeCleared = useAppSelector(
    (state) =>
      (state.compose.get('text') ?? '').trim().length === 0 &&
      state.compose.get('media_attachments').isEmpty(),
  );
  const wasSubmitting = useRef(false);

  useEffect(() => {
    if (wasSubmitting.current && !isSubmitting && open && composeCleared) {
      setOpen(false);
    }
    wasSubmitting.current = isSubmitting;
  }, [isSubmitting, composeCleared, open]);

  const openCompose = useCallback(() => setOpen(true), []);
  const closeCompose = useCallback(() => {
    setOpen(false);
    const { inReplyTo: r, quotedStatusId: q } = replyStateRef.current;
    if (r || q) {
      dispatch(resetCompose());
    }
  }, [dispatch]);

  useEffect(() => {
    if (!open) {
      return undefined;
    }

    document.body.classList.add('epsilon-compose-open');
    emitWebOverlay('compose', true);
    return () => {
      document.body.classList.remove('epsilon-compose-open');
      emitWebOverlay('compose', false);
    };
  }, [open]);

  useEffect(() => {
    if (!open && !hasNativeModal) {
      return undefined;
    }

    document.documentElement.classList.add('epsilon-modal-open');
    return () => {
      document.documentElement.classList.remove('epsilon-modal-open');
    };
  }, [open, hasNativeModal]);

  useEffect(() => {
    if (location.pathname === prevPath.current) {
      return;
    }

    if (location.pathname === '/publish') {
      setOpen(true);
      history.replace(prevPath.current);
      return;
    }

    prevPath.current = location.pathname;

    // An inline reply box (mounted on the destination page) owns the compose;
    // don't reset it out from under it on navigation.
    if (inlineReplyActiveRef.current) {
      return;
    }

    closeCompose();
  }, [location.pathname, history, closeCompose]);

  useEffect(() => {
    if (!open) {
      return undefined;
    }

    const handleKeyDown = (e) => {
      if (e.key === 'Escape' && !document.querySelector('.modal-root__overlay')) {
        closeCompose();
      }
    };

    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [open, closeCompose]);

  return (
    <EpsilonComposeContext.Provider value={{ open, openCompose, closeCompose, setInlineReplyActive }}>
      {children}
      {open && <EpsilonComposeOverlay onClose={closeCompose} concealed={hasNativeModal} />}
    </EpsilonComposeContext.Provider>
  );
};

EpsilonComposeProvider.propTypes = {
  children: PropTypes.node,
};

export default EpsilonComposeProvider;
