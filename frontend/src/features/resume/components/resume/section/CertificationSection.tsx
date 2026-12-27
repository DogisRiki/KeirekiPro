import type { Dayjs } from "dayjs";
import dayjs from "dayjs";
import { useState } from "react";

import { Autocomplete, DatePicker, TextField } from "@/components/ui";
import { InputGuide, NoEntrySelected, getExamples, useCertificationList, useResumeStore } from "@/features/resume";
import { stringListToBulletList } from "@/utils";

const DEFAULT_NAME = "新しい資格";

export const CertificationSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const updateEntry = useResumeStore((state) => state.updateEntry);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);
    const examples = getExamples(useResumeStore((state) => state.resume?.occupation));

    const { data: certificationData } = useCertificationList();
    const certificationOptions = certificationData?.names ?? [];

    // 入力値の状態管理（フォーカス時クリア用）
    const [inputValue, setInputValue] = useState<string | null>(null);

    const currentCertification = resume?.certifications?.find((cert) => cert.id === activeEntryId) ?? null;

    if (!currentCertification) {
        return <NoEntrySelected section="certification" message="一覧から資格を選択してください。" />;
    }

    const errors = getEntryErrors(currentCertification.id);

    const handleDateChange = (newValue: Dayjs | null) => {
        if (!currentCertification) return;
        updateEntry("certifications", currentCertification.id, {
            date: newValue ? newValue.format("YYYY-MM") : "",
        });
    };

    const handleNameChange = (_: React.SyntheticEvent, newValue: string | string[] | null) => {
        const value = Array.isArray(newValue) ? (newValue[0] ?? "") : (newValue ?? "");
        updateEntry("certifications", currentCertification.id, { name: value });
        setInputValue(null);
    };

    const handleNameInputChange = (_: React.SyntheticEvent, newInputValue: string) => {
        setInputValue(newInputValue);
        if (newInputValue !== currentCertification.name) {
            updateEntry("certifications", currentCertification.id, { name: newInputValue });
        }
    };

    const handleNameFocus = () => {
        if (currentCertification.name === DEFAULT_NAME) {
            updateEntry("certifications", currentCertification.id, { name: "" });
            setInputValue("");
        }
    };

    return (
        <>
            <Autocomplete
                freeSolo
                options={certificationOptions}
                value={currentCertification.name}
                inputValue={inputValue ?? currentCertification.name}
                onChange={handleNameChange}
                onInputChange={handleNameInputChange}
                renderInput={(params) => (
                    <TextField
                        {...params}
                        label="資格名"
                        required
                        error={!!errors.name?.length}
                        helperText={<InputGuide errors={errors.name} example={examples.certification} />}
                        onFocus={handleNameFocus}
                        slotProps={{
                            ...params.slotProps,
                            inputLabel: { ...params.slotProps.inputLabel, shrink: true },
                            formHelperText: { sx: { whiteSpace: "pre-line" } },
                        }}
                    />
                )}
                sx={{ mb: 4 }}
            />
            <DatePicker
                label="取得年月"
                value={currentCertification.date ? dayjs(currentCertification.date, "YYYY-MM") : null}
                onChange={handleDateChange}
                views={["year", "month"]}
                format="YYYY/MM"
                slotProps={{
                    textField: {
                        fullWidth: true,
                        required: true,
                        error: !!errors.date?.length,
                        helperText: stringListToBulletList(errors.date),
                        slotProps: {
                            inputLabel: { shrink: true },
                            formHelperText: { sx: { whiteSpace: "pre-line" } },
                        },
                    },
                    calendarHeader: { format: "YYYY/MM" },
                }}
            />
        </>
    );
};
