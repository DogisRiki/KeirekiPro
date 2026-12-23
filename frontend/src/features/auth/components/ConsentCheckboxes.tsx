import { Box, FormControlLabel } from "@mui/material";

import { Checkbox, Link } from "@/components/ui";
import { paths } from "@/config/paths";
import type { Consent } from "@/features/auth";

const ITEMS = [
    { name: "terms", label: "利用規約", to: paths.terms },
    { name: "privacy", label: "プライバシーポリシー", to: paths.privacy },
] as const;

export interface ConsentCheckboxesProps {
    consent: Consent;
    onChange: (consent: Consent) => void;
}

export const ConsentCheckboxes = ({ consent, onChange }: ConsentCheckboxesProps) => (
    <>
        {ITEMS.map(({ name, label, to }) => (
            <FormControlLabel
                key={name}
                control={
                    <Checkbox
                        name={name}
                        required
                        checked={consent[name]}
                        onChange={(e) => onChange({ ...consent, [name]: e.target.checked })}
                    />
                }
                label={
                    <Box component="span" sx={{ typography: "body2" }}>
                        <Link to={to} target="_blank" rel="noopener noreferrer" sx={{ typography: "body2" }}>
                            {label}
                        </Link>
                        に同意します。
                    </Box>
                }
            />
        ))}
    </>
);
