export class UpstreamUnavailableError extends Error {
    retryable;
    code = "upstream-unavailable";
    constructor(message = "Model service is temporarily unavailable.", retryable = true) {
        super(message);
        this.retryable = retryable;
        this.name = "UpstreamUnavailableError";
    }
}
export class UpstreamTimeoutError extends Error {
    code = "timeout";
    constructor(message = "Model request timed out.") {
        super(message);
        this.name = "UpstreamTimeoutError";
    }
}
