import { Outlet } from "react-router";

export const stubState = { throwInPage: false };

export const createStubPage = (name: string) => {
    const StubPage = () => {
        if (stubState.throwInPage) {
            throw new Error(`${name} failed`);
        }
        return <div>page:{name}</div>;
    };
    return StubPage;
};

export const createStubLayout = (name: string) => {
    const StubLayout = () => (
        <div data-testid={`layout:${name}`}>
            <Outlet />
        </div>
    );
    return StubLayout;
};
