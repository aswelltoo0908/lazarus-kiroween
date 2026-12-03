export class UpstreamUnavailableError extends Error {
    code = "upstream-unavailable";
    constructor(message = "Model service is temporarily unavailable.") {
        super(message);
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
