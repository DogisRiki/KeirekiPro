import { useState } from "react";

import { CreateResumeForm, useCreateResume, useGetResumeList } from "@/features/resume";

export const CreateResumeContainer = () => {
    const [resumeName, setResumeName] = useState("");
    const [copySourceId, setCopySourceId] = useState("");

    const createResumeMutation = useCreateResume({
        onCopySourceNotFound: () => setCopySourceId(""),
    });
    const { data } = useGetResumeList();

    const handleSubmit = () => {
        createResumeMutation.mutate({
            resumeName,
            resumeId: copySourceId || undefined,
        });
    };

    return (
        <CreateResumeForm
            resumeName={resumeName}
            copySourceId={copySourceId}
            copySourceOptions={data?.resumes ?? []}
            onResumeNameChange={setResumeName}
            onCopySourceChange={setCopySourceId}
            onSubmit={handleSubmit}
            loading={createResumeMutation.isPending}
        />
    );
};
