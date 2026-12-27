import type { Dayjs } from "dayjs";
import dayjs from "dayjs";

import { DatePicker, TextField } from "@/components/ui";
import {
    BASIC_INFO_ENTRY_ID,
    BASIC_INFO_FIELD_IDS,
    InputGuide,
    OccupationSelect,
    useResumeStore,
} from "@/features/resume";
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
                value={resume.resumeName}
                onChange={(e) => {
                    updateResume({ resumeName: e.target.value });
                }}
                error={!!errors.resumeName?.length}
                helperText={<InputGuide errors={errors.resumeName} example="KeirekiPro" />}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                sx={{ mb: 4 }}
            />
            <OccupationSelect />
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
                value={resume.lastName ?? ""}
                onChange={(e) => {
                    updateResume({ lastName: e.target.value });
                }}
                error={!!errors.lastName?.length}
                helperText={<InputGuide errors={errors.lastName} example="山田" />}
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
                value={resume.firstName ?? ""}
                onChange={(e) => {
                    updateResume({ firstName: e.target.value });
                }}
                error={!!errors.firstName?.length}
                helperText={<InputGuide errors={errors.firstName} example="太郎" />}
                slotProps={{
                    inputLabel: { shrink: true },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
            />
        </>
    );
};
