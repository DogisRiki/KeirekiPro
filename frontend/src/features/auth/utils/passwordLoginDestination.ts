import { paths } from "@/config/paths";
import { isPasskeySupported } from "@/lib/webauthn";
import type { User } from "@/types";

/**
 * パスワードでログインしたあとの行き先。パスキーを登録できる人には、先に登録の案内を出す
 */
export const getPasswordLoginDestination = (user: User): string =>
    user.passkeys.length === 0 && isPasskeySupported() ? paths.passkey.invite : paths.resume.list;
