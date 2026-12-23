export interface Consent {
    terms: boolean;
    privacy: boolean;
}

export const NO_CONSENT: Consent = { terms: false, privacy: false };

export const isConsentGiven = ({ terms, privacy }: Consent): boolean => terms && privacy;
