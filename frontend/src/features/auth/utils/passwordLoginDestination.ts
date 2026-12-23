import { paths } from "@/config/paths";
import { isPasskeySupported } from "@/lib/webauthn";
import type { User } from "@/types";

export const getPasswordLoginDestination = (user: User): string =>
    user.passkeys.length === 0 && isPasskeySupported() ? paths.passkey.invite : paths.resume.list;
