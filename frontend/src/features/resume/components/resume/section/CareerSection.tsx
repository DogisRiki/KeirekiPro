import { Box, FormControlLabel } from "@mui/material";
import type { Dayjs } from "dayjs";
import dayjs from "dayjs";

import { Checkbox, DatePicker, TextField } from "@/components/ui";
import { InputGuide, NoEntrySelected, useResumeStore } from "@/features/resume";
import { stringListToBulletList } from "@/utils";

const DEFAULT_NAME = "新しい職歴";

export const CareerSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const updateEntry = useResumeStore((state) => state.updateEntry);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);

    const currentCareer = resume?.careers?.find((career) => career.id === activeEntryId) ?? null;

    if (!currentCareer) {
        return <NoEntrySelected section="career" message="一覧から職歴を選択してください。" />;
    }

    const errors = getEntryErrors(currentCareer.id);

    const handleStartDateChange = (newValue: Dayjs | null) => {
        if (!currentCareer) return;
        updateEntry("careers", currentCareer.id, {
            startDate: newValue ? newValue.format("YYYY-MM") : "",
        });
    };

    const handleEndDateChange = (newValue: Dayjs | null) => {
        if (!currentCareer || currentCareer.active) return;
        updateEntry("careers", currentCareer.id, {
            endDate: newValue ? newValue.format("YYYY-MM") : null,
        });
    };

    const handleIsActiveChange = () => {
        if (!currentCareer) return;
        const newActive = !currentCareer.active;
        updateEntry("careers", currentCareer.id, {
            active: newActive,
            endDate: newActive ? null : currentCareer.endDate,
        });
    };

    const handleCompanyNameFocus = () => {
        if (currentCareer.companyName === DEFAULT_NAME) {
            updateEntry("careers", currentCareer.id, { companyName: "" });
        }
    };

    return (
        <>
            <TextField
                label="会社名"
                fullWidth
                required
                value={currentCareer.companyName}
                onChange={(e) => {
                    updateEntry("careers", currentCareer.id, { companyName: e.target.value });
                }}
                onFocus={handleCompanyNameFocus}
                error={!!errors.companyName?.length}
                helperText={<InputGuide errors={errors.companyName} example="株式会社ABC" />}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                sx={{ mb: 4 }}
            />
            <DatePicker
                label="入社年月"
                value={currentCareer.startDate ? dayjs(currentCareer.startDate, "YYYY-MM") : null}
                onChange={handleStartDateChange}
                views={["year", "month"]}
                format="YYYY/MM"
                slotProps={{
                    textField: {
                        fullWidth: true,
                        required: true,
                        sx: { mb: 2 },
                        error: !!errors.startDate?.length,
                        helperText: stringListToBulletList(errors.startDate),
                        slotProps: {
                            inputLabel: { shrink: true },
                            formHelperText: { sx: { whiteSpace: "pre-line" } },
                        },
                    },
                    calendarHeader: { format: "YYYY/MM" },
                }}
            />
            <Box sx={{ display: "flex", justifyContent: "flex-end" }}>
                <FormControlLabel
                    control={<Checkbox checked={currentCareer.active} onChange={handleIsActiveChange} />}
                    label="在職中"
                    sx={{
                        color: "text.secondary",
                        m: 0,
                    }}
                />
            </Box>
            <DatePicker
                label="退職年月"
                format="YYYY/MM"
                value={currentCareer.endDate ? dayjs(currentCareer.endDate, "YYYY-MM") : null}
                onChange={handleEndDateChange}
                disabled={currentCareer.active}
                slotProps={{
                    textField: {
                        fullWidth: true,
                        required: !currentCareer.active,
                        error: !!errors.endDate?.length,
                        helperText: stringListToBulletList(errors.endDate),
                        slotProps: {
                            inputLabel: { shrink: true },
                            formHelperText: { sx: { whiteSpace: "pre-line" } },
                        },
                    },
                    calendarHeader: { format: "YYYY/MM" },
                }}
                views={["year", "month"]}
            />
        </>
    );
};
