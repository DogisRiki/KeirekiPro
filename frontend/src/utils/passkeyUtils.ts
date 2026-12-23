import { passkeyMessage } from "@/config/messages";

/**
 * CSRF の検査で断られたときも 403 なので、本文の文言で見分ける
 */
export const isReauthenticationRequired = (error: unknown): boolean => {
    const { status, data } = error as { status?: unknown; data?: { message?: unknown } | null };
    return status === 403 && data?.message === passkeyMessage.reauthenticationRequired;
};
