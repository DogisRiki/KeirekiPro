import { Component, type ErrorInfo, type ReactNode } from "react";

import { ErrorFallback } from "@/components/errors/ErrorFallback";

interface ErrorBoundaryProps {
    children: ReactNode;
}

interface ErrorBoundaryState {
    hasError: boolean;
}

/**
 * 中身の描画で起きたエラーを受け止め、エラーの画面を出す部品。
 * React は、エラーを受け止める部品をクラスの部品でしか作れない
 */
export class ErrorBoundary extends Component<ErrorBoundaryProps, ErrorBoundaryState> {
    state: ErrorBoundaryState = { hasError: false };

    static getDerivedStateFromError(): ErrorBoundaryState {
        return { hasError: true };
    }

    componentDidCatch(error: Error, info: ErrorInfo) {
        // どの部品で起きたかを、開発者が開くコンソールに残す
        console.error(error, info.componentStack);
    }

    render() {
        if (this.state.hasError) {
            return <ErrorFallback />;
        }
        return this.props.children;
    }
}
