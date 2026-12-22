import ExpandMoreIcon from "@mui/icons-material/ExpandMore";
import type { SxProps, Theme } from "@mui/material";
import { Accordion, AccordionDetails, AccordionSummary, Typography } from "@mui/material";

import type { TechStack } from "@/features/resume";
import { TechStackField, techStackInfo, useResumeStore, useTechStackList } from "@/features/resume";
import { getNestedValue, setNestedValue } from "@/utils";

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

    const { data } = useTechStackList();

    const handleTechStackChange = (path: readonly string[], newValue: string[]) => {
        if (!currentProject || !currentTechStack) {
            return;
        }

        const nextTechStack: TechStack = {
            frontend: { ...currentTechStack.frontend },
            backend: { ...currentTechStack.backend },
            infrastructure: { ...currentTechStack.infrastructure },
            tools: { ...currentTechStack.tools },
        };

        const updated = setNestedValue(nextTechStack, path, newValue) as TechStack;

        updateEntry("projects", currentProject.id, {
            techStack: updated,
        });
    };

    return (
        <>
            {techStackInfo.map((section) => (
                <Accordion key={section.title} sx={accordionStyles}>
                    <AccordionSummary expandIcon={<ExpandMoreIcon />} sx={{ px: 2 }}>
                        <Typography
                            component="span"
                            sx={{
                                fontSize: "0.875rem",
                                fontWeight: 500,
                            }}
                        >
                            {section.title}
                        </Typography>
                    </AccordionSummary>
                    <AccordionDetails>
                        {section.fields.map((field, index) => (
                            <TechStackField
                                key={field.label}
                                label={field.label}
                                value={
                                    currentTechStack
                                        ? getNestedValue<TechStack, string[]>(currentTechStack, field.path)
                                        : []
                                }
                                options={data ? getNestedValue<TechStack, string[]>(data, field.path) : []}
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
