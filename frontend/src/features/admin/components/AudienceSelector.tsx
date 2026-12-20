import {
    Alert,
    Box,
    FormControl,
    FormControlLabel,
    FormHelperText,
    FormLabel,
    InputLabel,
    MenuItem,
    Radio,
    RadioGroup,
} from "@mui/material";
import dayjs from "dayjs";

import { DatePicker, Select } from "@/components/ui";
import { SelectedUserTable, UserSearchField, useAnnouncementDraftStore } from "@/features/admin";
import type {
    AnnouncementAudienceType,
    AnnouncementCatalogResponseFiltersItem,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

/** 送り先の決め方の選択肢 */
const AUDIENCE_OPTIONS: { value: AnnouncementAudienceType; label: string }[] = [
    { value: "all", label: "全ユーザー" },
    { value: "selected", label: "ユーザーを指定" },
    { value: "filter", label: "条件で絞り込み" },
];

interface AudienceSelectorProps {
    /** カタログの絞り込みの条件 */
    filters: AnnouncementCatalogResponseFiltersItem[];
}

/**
 * 送る画面の配信対象の欄
 * 選んだ決め方の欄だけを出す。「ユーザーを指定」では利用者を探す欄と選んだ利用者の表を、
 * 「条件で絞り込み」では条件と、条件の値の種類に合う値の欄を出す
 */
export const AudienceSelector = ({ filters }: AudienceSelectorProps) => {
    const { draft, selectAudienceType, updateDraft } = useAnnouncementDraftStore();
    const errors = useErrorMessageStore((state) => state.errors);

    const fieldError = (field: string) => stringListToBulletList(errors[field]);
    const hasError = (field: string) => !!errors[field]?.length;

    const filter = filters.find((f) => f.key === draft.filterKey);
    const withdrawnCount = draft.sourceAudience?.type === "selected" ? draft.sourceAudience.withdrawnSelectedCount : 0;

    return (
        <Box sx={{ mb: 3 }}>
            <FormControl component="fieldset" required error={hasError("audience")}>
                <FormLabel component="legend" id="announcement-audience-label">
                    配信対象
                </FormLabel>
                <RadioGroup
                    row
                    aria-labelledby="announcement-audience-label"
                    value={draft.audienceType ?? ""}
                    onChange={(e) => selectAudienceType(e.target.value as AnnouncementAudienceType)}
                >
                    {AUDIENCE_OPTIONS.map((option) => (
                        <FormControlLabel
                            key={option.value}
                            value={option.value}
                            control={<Radio />}
                            label={option.label}
                        />
                    ))}
                </RadioGroup>
                <FormHelperText sx={{ whiteSpace: "pre-line" }}>{fieldError("audience")}</FormHelperText>
            </FormControl>

            {draft.audienceType === "selected" && (
                <Box sx={{ mt: 1 }}>
                    {withdrawnCount > 0 && (
                        <Alert severity="info" sx={{ mb: 2 }}>
                            退会したユーザー {withdrawnCount} 人を選択から外しました。
                        </Alert>
                    )}
                    <UserSearchField
                        selectedUsers={draft.selectedUsers}
                        onAdd={(user) => updateDraft({ selectedUsers: [...draft.selectedUsers, user] })}
                        error={fieldError("audience.userIds")}
                    />
                    <SelectedUserTable
                        users={draft.selectedUsers}
                        onRemove={(userId) =>
                            updateDraft({ selectedUsers: draft.selectedUsers.filter((user) => user.id !== userId) })
                        }
                        onClear={() => updateDraft({ selectedUsers: [] })}
                    />
                </Box>
            )}

            {draft.audienceType === "filter" && (
                <Box sx={{ display: "flex", gap: 2, mt: 1, flexWrap: "wrap" }}>
                    <FormControl required error={hasError("audience.filter")} sx={{ flex: 1, minWidth: 200 }}>
                        <InputLabel id="announcement-filter-label">絞り込み条件</InputLabel>
                        <Select
                            labelId="announcement-filter-label"
                            label="絞り込み条件"
                            value={draft.filterKey}
                            // 条件を替えたら、前の条件の値は合わないので消す
                            onChange={(e) => updateDraft({ filterKey: e.target.value, filterValue: "" })}
                        >
                            {filters.map((f) => (
                                <MenuItem key={f.key} value={f.key}>
                                    {f.label}
                                </MenuItem>
                            ))}
                        </Select>
                        <FormHelperText sx={{ whiteSpace: "pre-line" }}>{fieldError("audience.filter")}</FormHelperText>
                    </FormControl>
                    {filter?.valueType === "choice" && (
                        <FormControl required error={hasError("audience.filter")} sx={{ flex: 1, minWidth: 200 }}>
                            <InputLabel id="announcement-filter-value-label">条件の値</InputLabel>
                            <Select
                                labelId="announcement-filter-value-label"
                                label="条件の値"
                                value={draft.filterValue}
                                onChange={(e) => updateDraft({ filterValue: e.target.value })}
                            >
                                {filter.choices.map((choice) => (
                                    <MenuItem key={choice.value} value={choice.value}>
                                        {choice.label}
                                    </MenuItem>
                                ))}
                            </Select>
                        </FormControl>
                    )}
                    {filter?.valueType === "date" && (
                        <Box sx={{ flex: 1, minWidth: 200 }}>
                            <DatePicker
                                label="条件の値"
                                value={draft.filterValue ? dayjs(draft.filterValue) : null}
                                onChange={(value) =>
                                    updateDraft({ filterValue: value?.isValid() ? value.format("YYYY-MM-DD") : "" })
                                }
                                format="YYYY/MM/DD"
                                slotProps={{ textField: { required: true, error: hasError("audience.filter") } }}
                            />
                        </Box>
                    )}
                </Box>
            )}
        </Box>
    );
};
