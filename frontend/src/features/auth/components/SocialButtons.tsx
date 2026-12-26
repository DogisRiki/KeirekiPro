import { BrandIcon, Button } from "@/components/ui";
import type { AuthProvider } from "@/types";

export interface SocialButtonsProps {
    action: "ログイン" | "登録";
    onSelect: (provider: AuthProvider) => void;
    disabled?: boolean;
}

export const SocialButtons = ({ action, onSelect, disabled = false }: SocialButtonsProps) => (
    <>
        <Button
            variant="outlined"
            startIcon={<BrandIcon brand="google" />}
            sx={{ width: "240px", mb: 2 }}
            onClick={() => onSelect("google")}
            disabled={disabled}
        >
            Googleで{action}
        </Button>
        <Button
            variant="outlined"
            startIcon={<BrandIcon brand="github" />}
            sx={{ width: "240px", mb: 2 }}
            onClick={() => onSelect("github")}
            disabled={disabled}
        >
            GitHubで{action}
        </Button>
    </>
);
