import ExpandMoreIcon from "@mui/icons-material/ExpandMore";
import type { SxProps, Theme } from "@mui/material";
import { Accordion, AccordionDetails, AccordionSummary, Typography } from "@mui/material";
import { useId } from "react";

import type { TechStack, TechStackSearchOption } from "@/features/resume";
import {
    TechStackField,
    techStackInfo,
    TechStackSearchField,
    useResumeStore,
    useTechStackList,
} from "@/features/resume";
import { getNestedValue, normalizeForCaseInsensitiveCompare, setNestedValue } from "@/utils";

const accordionStyles: SxProps<Theme> = {
    mb: 2,
    boxShadow: "none",
    "&:before": {
        display: "none",
    },
    "& .MuiAccordionSummary-root": {
        borderBottom: "1px solid",
        borderColor: "divider",
        minHeight: 48,
        "&.Mui-expanded": {
            minHeight: 48,
        },
    },
    "& .MuiAccordionSummary-content": {
        m: 0,
        minWidth: 0,
        flexDirection: { xs: "column", sm: "row" },
        justifyContent: "space-between",
        alignItems: { xs: "stretch", sm: "center" },
        columnGap: 2,
        "&.Mui-expanded": {
            m: 0,
        },
    },
    "& .MuiAccordionDetails-root": {
        p: 3,
    },
};

export const TechStackFieldList = () => {
    const { resume, activeEntryId, updateEntry } = useResumeStore();
    const currentProject = resume?.projects.find((project) => project.id === activeEntryId) ?? null;
    const currentTechStack: TechStack | null = currentProject?.techStack ?? null;

    const { data, isLoading } = useTechStackList();
    const summaryId = useId();

    const getAddedNames = (path: readonly string[]): string[] =>
        (currentTechStack && getNestedValue<TechStack, string[] | undefined>(currentTechStack, path)) ?? [];

    const handleTechStackChange = (path: readonly string[], newValue: string[]) => {
        if (!currentProject || !currentTechStack) {
            return;
        }

        const nextTechStack: TechStack = {
            frontend: { ...currentTechStack.frontend },
            backend: { ...currentTechStack.backend },
            mobile: { ...currentTechStack.mobile },
            embedded: { ...currentTechStack.embedded },
            infrastructure: { ...currentTechStack.infrastructure },
            dataAi: { ...currentTechStack.dataAi },
            tools: { ...currentTechStack.tools },
        };

        const updated = setNestedValue(nextTechStack, path, newValue) as TechStack;

        updateEntry("projects", currentProject.id, {
            techStack: updated,
        });
    };

    const isAdded = ({ name, path }: TechStackSearchOption) =>
        getAddedNames(path).some(
            (added) => normalizeForCaseInsensitiveCompare(added) === normalizeForCaseInsensitiveCompare(name),
        );

    return (
        <>
            <TechStackSearchField
                master={data}
                isLoading={isLoading}
                isAdded={isAdded}
                onAdd={({ name, path }) => handleTechStackChange(path, [...getAddedNames(path), name])}
            />
            {techStackInfo.map((section, sectionIndex) => (
                <Accordion key={section.title} sx={accordionStyles}>
                    <AccordionSummary
                        expandIcon={<ExpandMoreIcon />}
                        aria-labelledby={`${summaryId}-title-${sectionIndex}`}
                        aria-describedby={`${summaryId}-added-${sectionIndex}`}
                        sx={{ px: 2 }}
                    >
                        <Typography
                            component="span"
                            id={`${summaryId}-title-${sectionIndex}`}
                            sx={{
                                flexShrink: 0,
                                fontSize: "0.875rem",
                                fontWeight: 500,
                            }}
                        >
                            {section.title}
                        </Typography>
                        <Typography
                            component="span"
                            id={`${summaryId}-added-${sectionIndex}`}
                            noWrap
                            sx={{ minWidth: 0, fontSize: { xs: 12, sm: 13 }, color: "text.secondary" }}
                        >
                            {section.fields.flatMap(({ path }) => getAddedNames(path)).join("、")}
                        </Typography>
                    </AccordionSummary>
                    <AccordionDetails>
                        {section.fields.map((field, index) => (
                            <TechStackField
                                key={field.label}
                                label={field.label}
                                value={getAddedNames(field.path)}
                                options={
                                    (data && getNestedValue<TechStack, string[] | undefined>(data, field.path)) ?? []
                                }
                                onChange={(newValue) => handleTechStackChange(field.path, newValue)}
                                isLast={index === section.fields.length - 1}
                            />
                        ))}
                    </AccordionDetails>
                </Accordion>
            ))}
        </>
    );
};
