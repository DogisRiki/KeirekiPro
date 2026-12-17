import SearchIcon from "@mui/icons-material/Search";
import { Box, InputAdornment, Typography } from "@mui/material";
import dayjs from "dayjs";
import { useState } from "react";

import { Autocomplete, TextField } from "@/components/ui";
import type { DraftSelectedUser } from "@/features/admin";
import { useSearchAdminUsers } from "@/features/admin";
import { useDebouncedValue } from "@/hooks";
import type { AdminUserSearchResponseItemsItem } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 入れ終えてから探すまでの時間(ミリ秒) */
const SEARCH_DELAY_MS = 300;

interface UserSearchFieldProps {
    /** もう選んでいる利用者。候補に出さない */
    selectedUsers: DraftSelectedUser[];
    /** 候補を押した利用者を、選んだ利用者に足す */
    onAdd: (user: DraftSelectedUser) => void;
    /** 欄の誤りの文 */
    error?: string;
}

/** 共通の Autocomplete は値の型を広く取るので、候補の利用者だけを通す */
const isUser = (value: unknown): value is AdminUserSearchResponseItemsItem =>
    typeof value === "object" && value !== null && !Array.isArray(value);

/**
 * 送り先に選ぶ利用者を探す欄
 * 入れ終えて300ミリ秒後に、名前かメールアドレスで利用者を探し、候補にユーザー名とメールアドレスと登録日を出す
 */
export const UserSearchField = ({ selectedUsers, onAdd, error }: UserSearchFieldProps) => {
    const [inputValue, setInputValue] = useState("");
    const query = useDebouncedValue(inputValue, SEARCH_DELAY_MS);
    const search = useSearchAdminUsers(query);

    const selectedIds = new Set(selectedUsers.map((user) => user.id));
    const options = query.trim() === "" ? [] : (search.data ?? []).filter((user) => !selectedIds.has(user.id));

    return (
        <Autocomplete<AdminUserSearchResponseItemsItem>
            options={options}
            value={null}
            inputValue={inputValue}
            onInputChange={(_, value, reason) => {
                // 候補を押したあとに、欄が選んだ名前で埋まらないようにする
                if (reason !== "reset") setInputValue(value);
            }}
            onChange={(_, user) => {
                if (!isUser(user)) return;
                onAdd({ id: user.id, username: user.username, email: user.email });
                setInputValue("");
            }}
            // 探す処理は backend がするので、候補を画面で絞らない
            filterOptions={(x) => x}
            getOptionLabel={(user) => (isUser(user) ? user.username : "")}
            loading={search.isFetching}
            loadingText="検索中…"
            noOptionsText={
                query.trim() === "" ? "ユーザー名かメールアドレスを入力してください" : "該当するユーザーがいません"
            }
            renderOption={(props, user) => {
                const { key, ...optionProps } = props;
                return (
                    <Box component="li" key={key} {...optionProps}>
                        <Box sx={{ display: "flex", width: "100%", alignItems: "center", gap: 2 }}>
                            <Box sx={{ flexGrow: 1, minWidth: 0 }}>
                                <Typography variant="body2">{user.username}</Typography>
                                <Typography variant="caption" color="text.secondary">
                                    {user.email}
                                </Typography>
                            </Box>
                            <Typography variant="caption" color="text.secondary" sx={{ whiteSpace: "nowrap" }}>
                                登録日 {dayjs(user.createdAt).format("YYYY/MM/DD")}
                            </Typography>
                        </Box>
                    </Box>
                );
            }}
            renderInput={(params) => (
                <TextField
                    {...params}
                    label="ユーザー"
                    required
                    error={!!error}
                    helperText={error || undefined}
                    slotProps={{
                        ...params.slotProps,
                        input: {
                            ...params.slotProps.input,
                            endAdornment: (
                                <InputAdornment position="end">
                                    <SearchIcon />
                                </InputAdornment>
                            ),
                        },
                        formHelperText: { sx: { whiteSpace: "pre-line" } },
                    }}
                />
            )}
        />
    );
};
