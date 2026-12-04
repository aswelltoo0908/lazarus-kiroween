import {
  UpstreamTimeoutError, UpstreamUnavailableError,
  type ModelProvider, type ProviderContext, type ProviderResult
} from "./types.js";

type UserContent = string | Array<
  { type: "text"; text: string } | { type: "image_url"; image_url: { url: string } }
>;

export class OpenAIProvider implements ModelProvider {
  readonly name = "openai";
  readonly source = "live";

  constructor(private readonly apiKey: string | undefined, readonly modelId: string) {}

  async isAvailable(): Promise<boolean> {
    if (!this.apiKey) throw new UpstreamUnavailableError("OpenAI is missing its server-side API key.", false);
    return true;
  }

  completeText(system: string, prompt: string, context?: ProviderContext): Promise<ProviderResult> {
    return this.complete(system, prompt, context);
  }

  completeVision(system: string, prompt: string, image: Uint8Array, context?: ProviderContext): Promise<ProviderResult> {
    return this.complete(system, [
      { type: "text", text: prompt },
      { type: "image_url", image_url: { url: "data:image/jpeg;base64," + Buffer.from(image).toString("base64") } }
    ], context);
  }

  private async complete(system: string, content: UserContent, context?: ProviderContext): Promise<ProviderResult> {
    await this.isAvailable();
    // Every validation retry uses the original HTTP request's deadline.
    const signal = context?.signal ?? AbortSignal.timeout(28_000);
    try {
      signal.throwIfAborted();
      const res = await fetch("https://api.openai.com/v1/chat/completions", {
        method: "POST", signal, redirect: "error",
        headers: { Authorization: "Bearer " + this.apiKey, "Content-Type": "application/json" },
        body: JSON.stringify({
          model: this.modelId, store: false, response_format: { type: "json_object" },
          max_completion_tokens: context?.task === "turn" || context?.task === "write" ? 2500 : 900,
          messages: [{ role: "system", content: system }, { role: "user", content }]
        })
      });
      if (!res.ok) {
        await res.body?.cancel();
        if (res.status === 408 || res.status === 504) throw new UpstreamTimeoutError();
        if ([400, 401, 403, 404].includes(res.status)) {
          throw new UpstreamUnavailableError("OpenAI rejected this request. Check the server's key and model configuration.", false);
        }
        if (res.status === 429) throw new UpstreamUnavailableError("OpenAI's rate or usage limit was reached. Check the API account or try again later.");
        throw new UpstreamUnavailableError("OpenAI is temporarily unavailable. Please try again.");
      }
      const completion = await res.json();
      const choice = completion?.choices?.[0];
      // A truncated or refused result also goes through the shared validation path.
      const rawText = choice?.finish_reason === "stop" && typeof choice.message?.content === "string" && !choice.message.refusal
        ? choice.message.content : "";
      return { rawText, usage: { inputTokens: completion?.usage?.prompt_tokens, outputTokens: completion?.usage?.completion_tokens } };
    } catch (error) {
      if (signal.aborted || error instanceof UpstreamTimeoutError) throw new UpstreamTimeoutError();
      if (error instanceof UpstreamUnavailableError) throw error;
      throw new UpstreamUnavailableError("Could not reach OpenAI or read its response. Please try again.");
    }
  }
}
