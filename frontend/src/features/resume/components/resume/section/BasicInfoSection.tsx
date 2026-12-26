import type { Dayjs } from "dayjs";
import dayjs from "dayjs";

import { DatePicker, TextField } from "@/components/ui";
import { BASIC_INFO_ENTRY_ID, BASIC_INFO_FIELD_IDS, useResumeStore } from "@/features/resume";
import { stringListToBulletList } from "@/utils";

export const BasicInfoSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const updateResume = useResumeStore((state) => state.updateResume);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);

    const errors = getEntryErrors(BASIC_INFO_ENTRY_ID);

    if (!resume) {
        return null;
    }

    const handleDateChange = (newValue: Dayjs | null) => {
        updateResume({
            date: newValue && newValue.isValid() ? newValue.format("YYYY-MM-DD") : "",
        });
    };

    return (
        <>
            <TextField
                label="職務経歴書名"
                fullWidth
                required
                placeholder="（例）KeirekiPro"
                value={resume.resumeName}
                onChange={(e) => {
                    updateResume({ resumeName: e.target.value });
                }}
                error={!!errors.resumeName?.length}
                helperText={stringListToBulletList(errors.resumeName)}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                sx={{ mb: 4 }}
            />
            <DatePicker
                label="日付"
                value={resume.date ? dayjs(resume.date, "YYYY-MM-DD") : null}
                onChange={handleDateChange}
                format="YYYY/MM/DD"
                slotProps={{
                    textField: {
                        id: BASIC_INFO_FIELD_IDS.date,
                        fullWidth: true,
                        required: true,
                        sx: { mb: 4 },
                        error: !!errors.date?.length,
                        helperText: stringListToBulletList(errors.date),
                        slotProps: {
                            inputLabel: { shrink: true },
                            formHelperText: { sx: { whiteSpace: "pre-line" } },
                        },
                    },
                }}
            />
            <TextField
                id={BASIC_INFO_FIELD_IDS.lastName}
                label="姓"
                fullWidth
                required
                placeholder="（例）山田"
                value={resume.lastName ?? ""}
                onChange={(e) => {
                    updateResume({ lastName: e.target.value });
                }}
                error={!!errors.lastName?.length}
                helperText={stringListToBulletList(errors.lastName)}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                sx={{ mb: 4 }}
            />
            <TextField
                id={BASIC_INFO_FIELD_IDS.firstName}
                label="名"
                fullWidth
                required
                placeholder="（例）太郎"
                value={resume.firstName ?? ""}
                onChange={(e) => {
                    updateResume({ firstName: e.target.value });
                }}
                error={!!errors.firstName?.length}
                helperText={stringListToBulletList(errors.firstName)}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
            />
        </>
    );
};
