import SearchIcon from "@mui/icons-material/Search";
import { Box, InputAdornment } from "@mui/material";
import { useMemo, useState } from "react";

import { Autocomplete, TextField } from "@/components/ui";
import type { TechStack, TechStackSearchOption } from "@/features/resume";
import {
    createTechStackSearchOptions,
    filterTechStackSearchOptions,
    InputGuide,
    getExamples,
    useResumeStore,
} from "@/features/resume";

interface TechStackSearchFieldProps {
    master: TechStack | undefined;
    isLoading: boolean;
    isAdded: (option: TechStackSearchOption) => boolean;
    onAdd: (option: TechStackSearchOption) => void;
}

export const TechStackSearchField = ({ master, isLoading, isAdded, onAdd }: TechStackSearchFieldProps) => {
    const occupation = useResumeStore((state) => state.resume?.occupation ?? null);
    const examples = getExamples(occupation);
    const [inputValue, setInputValue] = useState("");
    const options = useMemo(() => (master ? createTechStackSearchOptions(master) : []), [master]);

    return (
        <Autocomplete<TechStackSearchOption>
            options={options}
            value={null}
            onChange={(_event, option) => {
                if (option) onAdd(option as TechStackSearchOption);
                // 入力した文字が選択した技術の名前と同じときは、onInputChange が呼ばれない
                setInputValue("");
            }}
            inputValue={inputValue}
            // 入力項目から離れたときにも呼ばれる。次の検索のために空に戻す
            onInputChange={(_event, newValue, reason) => setInputValue(reason === "input" ? newValue : "")}
            open={inputValue.trim() !== ""}
            onClose={(_event, reason) => {
                if (reason === "escape") setInputValue("");
            }}
            autoHighlight
            forcePopupIcon={false}
            loading={isLoading}
            loadingText="候補を読み込んでいます。"
            noOptionsText="候補にない技術は、下の分類を開いて入力できます。"
            filterOptions={(all, state) => filterTechStackSearchOptions(all, state.inputValue, occupation)}
            getOptionLabel={(option) => (option as TechStackSearchOption).name}
            getOptionKey={(option) => {
                const { name, path } = option as TechStackSearchOption;
                return [...path, name].join("/");
            }}
            getOptionDisabled={isAdded}
            renderOption={({ key, ...optionProps }, option) => (
                <Box component="li" key={key} {...optionProps}>
                    <Box
                        sx={{
                            width: "100%",
                            display: "flex",
                            flexDirection: { xs: "column", sm: "row" },
                            justifyContent: "space-between",
                            alignItems: { xs: "flex-start", sm: "center" },
                            columnGap: 1.5,
                        }}
                    >
                        <span>{isAdded(option) ? `${option.name}（追加済み）` : option.name}</span>
                        <Box component="span" sx={{ color: "text.secondary", fontSize: { xs: 12, sm: 13 } }}>
                            {option.categoryLabel}
                        </Box>
                    </Box>
                </Box>
            )}
            renderInput={(params) => (
                <TextField
                    {...params}
                    label="技術スタックを検索して追加"
                    helperText={<InputGuide example={examples.techStack} />}
                    slotProps={{
                        ...params.slotProps,
                        inputLabel: { ...params.slotProps.inputLabel, shrink: true },
                        input: {
                            ...params.slotProps.input,
                            startAdornment: (
                                <InputAdornment position="start">
                                    <SearchIcon />
                                </InputAdornment>
                            ),
                        },
                    }}
                />
            )}
            sx={{ mb: 2 }}
        />
    );
};
