import { Box, FormControl, FormControlLabel, FormLabel, Radio, RadioGroup } from "@mui/material";
import type { Dayjs } from "dayjs";
import dayjs from "dayjs";

import { Checkbox, DatePicker, TextField } from "@/components/ui";
import type { ContractType } from "@/features/resume";
import { InputGuide, NoEntrySelected, useResumeStore } from "@/features/resume";
import { stringListToBulletList } from "@/utils";

const DEFAULT_NAME = "新しい職歴";

const LABELS = {
    employee: {
        companyName: "会社名",
        companyExample: "株式会社ABC",
        startDate: "入社年月",
        active: "在職中",
        endDate: "退職年月",
    },
    freelance: {
        companyName: "取引先名・屋号",
        companyExample: "株式会社ABC、○○開発事務所",
        startDate: "開始年月",
        active: "継続中",
        endDate: "終了年月",
    },
} as const satisfies Record<ContractType, Record<string, string>>;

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
    const labels = LABELS[currentCareer.contractType];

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
            <FormControl component="fieldset" sx={{ mb: 3 }}>
                <FormLabel component="legend" id="career-contract-type-label">
                    就業形態
                </FormLabel>
                <RadioGroup
                    row
                    aria-labelledby="career-contract-type-label"
                    value={currentCareer.contractType}
                    onChange={(e) =>
                        updateEntry("careers", currentCareer.id, { contractType: e.target.value as ContractType })
                    }
                >
                    <FormControlLabel value="employee" control={<Radio />} label="会社員" />
                    <FormControlLabel value="freelance" control={<Radio />} label="業務委託・フリーランス" />
                </RadioGroup>
            </FormControl>
            <TextField
                label={labels.companyName}
                fullWidth
                required
                value={currentCareer.companyName}
                onChange={(e) => {
                    updateEntry("careers", currentCareer.id, { companyName: e.target.value });
                }}
                onFocus={handleCompanyNameFocus}
                error={!!errors.companyName?.length}
                helperText={<InputGuide errors={errors.companyName} example={labels.companyExample} />}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                sx={{ mb: 4 }}
            />
            <DatePicker
                label={labels.startDate}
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
                    label={labels.active}
                    sx={{
                        color: "text.secondary",
                        m: 0,
                    }}
                />
            </Box>
            <DatePicker
                label={labels.endDate}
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
