import { useState } from "react";

import { Autocomplete, TextField } from "@/components/ui";
import { env } from "@/config/env";
import { InputGuide, NoEntrySelected, getExamples, useResumeStore, useSnsPlatformList } from "@/features/resume";

const DEFAULT_NAME = "新しいSNSプラットフォーム";

export const SnsPlatformSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const updateEntry = useResumeStore((state) => state.updateEntry);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);
    const occupation = useResumeStore((state) => state.resume?.occupation);
    const examples = getExamples(occupation).snsPlatform;

    const { data: snsPlatformData } = useSnsPlatformList();
    const snsPlatformOptions = snsPlatformData?.names ?? [];

    // 入力値の状態管理（フォーカス時クリア用）
    const [inputValue, setInputValue] = useState<string | null>(null);

    const currentSnsPlatform = resume?.snsPlatforms?.find((s) => s.id === activeEntryId) ?? null;

    if (!currentSnsPlatform) {
        return <NoEntrySelected section="snsPlatform" message="一覧からSNSを選択してください。" />;
    }

    const errors = getEntryErrors(currentSnsPlatform.id);

    const handleNameChange = (_: React.SyntheticEvent, newValue: string | string[] | null) => {
        const value = Array.isArray(newValue) ? (newValue[0] ?? "") : (newValue ?? "");
        updateEntry("snsPlatforms", currentSnsPlatform.id, { name: value });
        setInputValue(null);
    };

    const handleNameInputChange = (_: React.SyntheticEvent, newInputValue: string) => {
        setInputValue(newInputValue);
        if (newInputValue !== currentSnsPlatform.name) {
            updateEntry("snsPlatforms", currentSnsPlatform.id, { name: newInputValue });
        }
    };

    const handleNameFocus = () => {
        if (currentSnsPlatform.name === DEFAULT_NAME) {
            updateEntry("snsPlatforms", currentSnsPlatform.id, { name: "" });
            setInputValue("");
        }
    };

    return (
        <>
            <Autocomplete
                freeSolo
                options={snsPlatformOptions}
                value={currentSnsPlatform.name}
                inputValue={inputValue ?? currentSnsPlatform.name}
                onChange={handleNameChange}
                onInputChange={handleNameInputChange}
                renderInput={(params) => (
                    <TextField
                        {...params}
                        label="プラットフォーム名"
                        required
                        error={!!errors.name?.length}
                        helperText={<InputGuide errors={errors.name} example={examples.name} />}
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
            <TextField
                type="url"
                label="リンク"
                fullWidth
                required
                value={currentSnsPlatform.link}
                onChange={(e) => updateEntry("snsPlatforms", currentSnsPlatform.id, { link: e.target.value })}
                error={!!errors.link?.length}
                helperText={<InputGuide errors={errors.link} example={occupation ? examples.link : env.APP_URL} />}
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
            />
        </>
    );
};
