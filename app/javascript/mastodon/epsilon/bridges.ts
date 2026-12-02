// Bridge state + platform limits injected by the backend
// (Epsilon::InitialStateBridgesExtension). Single read, typed loosely on
// purpose: the backend registry (Epsilon::Bridge::Limits) is the source
// of truth and may grow fields.

import { initialState } from 'mastodon/initial_state';

export interface EpsilonBridgePlatform {
  linked: boolean;
  sending?: boolean;
  premium?: boolean;
}

export interface EpsilonBridges {
  x?: EpsilonBridgePlatform;
  linkedin?: EpsilonBridgePlatform;
  limits?: {
    x?: Record<string, number>;
    linkedin?: Record<string, number>;
  };
}

const raw = initialState as unknown as
  | { epsilon_bridges?: EpsilonBridges }
  | undefined;

export const epsilonBridges: EpsilonBridges | null =
  raw?.epsilon_bridges ?? null;
