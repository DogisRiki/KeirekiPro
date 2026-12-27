import type { SelectChangeEvent } from "@mui/material";
import { Box, FormControl, FormControlLabel, FormHelperText, InputLabel, ListItemText, MenuItem } from "@mui/material";
import type { Dayjs } from "dayjs";
import dayjs from "dayjs";
import { useState } from "react";

import { Autocomplete, Checkbox, DatePicker, Select, TextField } from "@/components/ui";
import type { ProcessName } from "@/features/resume";
import {
    getProcessOptions,
    InputGuide,
    LONG_TEXT_MAX_LENGTH,
    NoEntrySelected,
    getExamples,
    isProcessSelected,
    processList,
    toProcessFields,
    TechStackFieldList,
    useResumeStore,
} from "@/features/resume";
import { stringListToBulletList } from "@/utils";

const MenuProps = {
    slotProps: {
        paper: {
            style: {
                maxHeight: 48 * 4.5 + 8,
                width: 250,
            },
        },
    },
};

const DEFAULT_NAME = "新しいプロジェクト";

export const ProjectSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const updateEntry = useResumeStore((state) => state.updateEntry);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);
    const occupation = useResumeStore((state) => state.resume?.occupation ?? null);
    const examples = getExamples(occupation).project;
    // 選択を外した工程が一覧から直ちに無くなると、フォーカスが失われ、Esc で閉じられなくなる。開いている間は、開いたときの選択肢を表示する
    const [openedProcessOptions, setOpenedProcessOptions] = useState<ProcessName[] | null>(null);

    // 退職した会社から業務委託で受注すると、同じ会社名の職歴が2件になる
    const companyNameOptions = [...new Set(resume?.careers?.map((c) => c.companyName))];

    const currentProject = resume?.projects?.find((p) => p.id === activeEntryId) ?? null;

    if (!currentProject) {
        return <NoEntrySelected section="project" message="一覧からプロジェクトを選択してください。" />;
    }

    const errors = getEntryErrors(currentProject.id);

    const processOptions = getProcessOptions(occupation, currentProject);
    const selectedProcesses = processOptions.filter((name) => isProcessSelected(currentProject, name));

    const handleCompanyNameChange = (_: React.SyntheticEvent, newValue: string | string[] | null) => {
        const value = Array.isArray(newValue) ? (newValue[0] ?? "") : (newValue ?? "");
        updateEntry("projects", currentProject.id, { companyName: value });
    };

    const handleCompanyNameInputChange = (_: React.SyntheticEvent, newInputValue: string) => {
        if (newInputValue !== currentProject.companyName) {
            updateEntry("projects", currentProject.id, { companyName: newInputValue });
        }
    };

    const handleStartDateChange = (newValue: Dayjs | null) => {
        updateEntry("projects", currentProject.id, { startDate: newValue ? newValue.format("YYYY-MM") : "" });
    };

    const handleEndDateChange = (newValue: Dayjs | null) => {
        if (!currentProject.active) {
            updateEntry("projects", currentProject.id, { endDate: newValue ? newValue.format("YYYY-MM") : null });
        }
    };

    const handleIsActiveChange = () => {
        const newActive = !currentProject.active;
        updateEntry("projects", currentProject.id, {
            active: newActive,
            endDate: newActive ? null : currentProject.endDate,
        });
    };

    const handleProcessChange = (event: SelectChangeEvent<string[]>) => {
        const value = event.target.value;
        const selectedValues = typeof value === "string" ? value.split(",") : value;
        updateEntry("projects", currentProject.id, toProcessFields(selectedValues as ProcessName[]));
    };

    const handleNameFocus = (event: React.FocusEvent<HTMLInputElement | HTMLTextAreaElement>) => {
        if (currentProject.name === DEFAULT_NAME) {
            updateEntry("projects", currentProject.id, { name: "" });
        } else if (currentProject.name.endsWith("（コピー）")) {
            event.target.select();
        }
    };

    const hasProcessError =
        !!errors.requirements?.length ||
        !!errors.basicDesign?.length ||
        !!errors.detailedDesign?.length ||
        !!errors.implementation?.length ||
        !!errors.integrationTest?.length ||
        !!errors.systemTest?.length ||
        !!errors.additionalProcesses?.length ||
        !!errors.maintenance?.length;

    const slotProps = { inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } };

    return (
        <>
            <Autocomplete
                freeSolo
                options={companyNameOptions}
                value={currentProject.companyName}
                onChange={handleCompanyNameChange}
                onInputChange={handleCompanyNameInputChange}
                renderInput={(params) => (
                    <TextField
                        {...params}
                        label="会社名"
                        required
                        error={!!errors.companyName?.length}
                        helperText={<InputGuide errors={errors.companyName} example="株式会社ABC" />}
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
                label="プロジェクト開始年月"
                value={currentProject.startDate ? dayjs(currentProject.startDate, "YYYY-MM") : null}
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
                    control={<Checkbox checked={currentProject.active} onChange={handleIsActiveChange} />}
                    label="現在も担当中"
                    sx={{ color: "text.secondary", m: 0 }}
                />
            </Box>
            <DatePicker
                label="プロジェクト終了年月"
                format="YYYY/MM"
                value={currentProject.endDate ? dayjs(currentProject.endDate, "YYYY-MM") : null}
                onChange={handleEndDateChange}
                disabled={currentProject.active}
                views={["year", "month"]}
                slotProps={{
                    textField: {
                        fullWidth: true,
                        required: !currentProject.active,
                        sx: { mb: 4 },
                        error: !!errors.endDate?.length,
                        helperText: stringListToBulletList(errors.endDate),
                        slotProps: {
                            inputLabel: { shrink: true },
                            formHelperText: { sx: { whiteSpace: "pre-line" } },
                        },
                    },
                    calendarHeader: { format: "YYYY/MM" },
                }}
            />
            <TextField
                label="プロジェクト名"
                fullWidth
                required
                value={currentProject.name}
                onChange={(e) => updateEntry("projects", currentProject.id, { name: e.target.value })}
                onFocus={handleNameFocus}
                error={!!errors.name?.length}
                helperText={<InputGuide errors={errors.name} example={examples.name} />}
                slotProps={slotProps}
                sx={{ mb: 4 }}
            />
            <TextField
                label="プロジェクト概要"
                fullWidth
                required
                multiline
                minRows={4}
                value={currentProject.overview}
                onChange={(e) => updateEntry("projects", currentProject.id, { overview: e.target.value })}
                error={!!errors.overview?.length}
                helperText={
                    <InputGuide
                        errors={errors.overview}
                        example={examples.overview}
                        count={{ value: currentProject.overview, max: LONG_TEXT_MAX_LENGTH }}
                    />
                }
                slotProps={slotProps}
                sx={{ mb: 4 }}
            />
            <TextField
                type="url"
                label="URL"
                fullWidth
                value={currentProject.url}
                onChange={(e) => updateEntry("projects", currentProject.id, { url: e.target.value })}
                error={!!errors.url?.length}
                helperText={<InputGuide errors={errors.url} example="https://example.com" />}
                slotProps={slotProps}
                sx={{ mb: 4 }}
            />
            <TextField
                label="チーム構成"
                fullWidth
                required
                value={currentProject.teamComp}
                onChange={(e) => updateEntry("projects", currentProject.id, { teamComp: e.target.value })}
                error={!!errors.teamComp?.length}
                helperText={<InputGuide errors={errors.teamComp} example={examples.teamComp} />}
                slotProps={slotProps}
                sx={{ mb: 4 }}
            />
            <TextField
                label="規模"
                fullWidth
                value={currentProject.scale}
                onChange={(e) => updateEntry("projects", currentProject.id, { scale: e.target.value })}
                error={!!errors.scale?.length}
                helperText={<InputGuide errors={errors.scale} example={examples.scale} />}
                slotProps={slotProps}
                sx={{ mb: 4 }}
            />
            <TextField
                label="役割"
                fullWidth
                required
                value={currentProject.role}
                onChange={(e) => updateEntry("projects", currentProject.id, { role: e.target.value })}
                error={!!errors.role?.length}
                helperText={<InputGuide errors={errors.role} example={examples.role} />}
                slotProps={slotProps}
                sx={{ mb: 4 }}
            />
            <TextField
                label="主な成果"
                fullWidth
                required
                multiline
                minRows={10}
                value={currentProject.achievement}
                onChange={(e) => updateEntry("projects", currentProject.id, { achievement: e.target.value })}
                error={!!errors.achievement?.length}
                helperText={
                    <InputGuide
                        errors={errors.achievement}
                        example={examples.achievements.join("\n")}
                        count={{ value: currentProject.achievement, max: LONG_TEXT_MAX_LENGTH }}
                    />
                }
                slotProps={slotProps}
                sx={{ mb: 4 }}
            />
            <FormControl fullWidth variant="outlined" sx={{ mb: 4 }} error={hasProcessError}>
                <InputLabel shrink>作業工程</InputLabel>
                <Select
                    multiple
                    value={selectedProcesses}
                    onChange={handleProcessChange}
                    onOpen={() => setOpenedProcessOptions(processOptions)}
                    onClose={() => setOpenedProcessOptions(null)}
                    renderValue={(selected: ProcessName[]) => selected.map((key) => processList[key]).join("、")}
                    MenuProps={MenuProps}
                    label="作業工程"
                    notched
                    error={hasProcessError}
                >
                    {(openedProcessOptions ?? processOptions).map((key) => (
                        <MenuItem key={key} value={key}>
                            <Checkbox checked={selectedProcesses.includes(key)} />
                            <ListItemText primary={processList[key]} />
                        </MenuItem>
                    ))}
                </Select>
                {hasProcessError && (
                    <FormHelperText sx={{ whiteSpace: "pre-line" }}>
                        {stringListToBulletList(
                            [
                                ...(errors.requirements ?? []),
                                ...(errors.basicDesign ?? []),
                                ...(errors.additionalProcesses ?? []),
                                ...(errors.detailedDesign ?? []),
                                ...(errors.implementation ?? []),
                                ...(errors.integrationTest ?? []),
                                ...(errors.systemTest ?? []),
                                ...(errors.maintenance ?? []),
                            ].filter((v, i, a) => a.indexOf(v) === i),
                        )}
                    </FormHelperText>
                )}
            </FormControl>
            {!!errors.techStack?.length && (
                <FormHelperText error sx={{ whiteSpace: "pre-line", mb: 1 }}>
                    {stringListToBulletList(errors.techStack)}
                </FormHelperText>
            )}
            <TechStackFieldList />
        </>
    );
};
