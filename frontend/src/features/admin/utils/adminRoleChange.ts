import type { AdminRoleChangePerson, AdminRoleChangeType } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 登録していないメールアドレスなど、値が無い欄に出す */
export const NO_VALUE = "-";

export const ROLE_CHANGE_LABELS: Record<AdminRoleChangeType, string> = {
    grant: "権限付与",
    revoke: "権限解除",
    grant_command: "権限付与（コマンド）",
    revoke_command: "権限解除（コマンド）",
};

export const personName = ({ kind, username }: AdminRoleChangePerson): string => {
    switch (kind) {
        case "command":
            return "コマンド";
        case "withdrawn":
            return "退会済み";
        default:
            return username || NO_VALUE;
    }
};

export const personEmail = ({ email }: AdminRoleChangePerson): string => email || NO_VALUE;
