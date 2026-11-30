// Minimal Gemini REST client with timeout, retry/backoff and structured output.
// The API key is read from the GEMINI_API_KEY function secret – never from the app.

import { extractCandidateText, responseSchema, systemInstruction, userPrompt } from './validate.ts'
import type { ParserRequest } from './validate.ts'

export interface GeminiConfiguration {
  /** Central model choice. Override with the GEMINI_MODEL secret without redeploying code. */
  model: string
  maxOutputTokens: number
  temperature: number
  timeoutMs: number
  maxRetries: number
  /** Gemini 3.x thinking level; empty string omits the field. */
  thinkingLevel: string
  endpoint: string
}

export function loadConfiguration(env: (key: string) => string | undefined): GeminiConfiguration {
  return {
    model: env('GEMINI_MODEL') || 'gemini-3.8-flash',
    maxOutputTokens: Number(env('GEMINI_MAX_OUTPUT_TOKENS') || 1024),
    temperature: Number(env('GEMINI_TEMPERATURE') || 0.1),
    timeoutMs: Number(env('GEMINI_TIMEOUT_MS') || 12000),
    maxRetries: Number(env('GEMINI_MAX_RETRIES') || 2),
    thinkingLevel: env('GEMINI_THINKING_LEVEL') ?? 'low',
    endpoint: env('GEMINI_ENDPOINT') || 'https://generativelanguage.googleapis.com/v1beta',
  }
}

export class GeminiError extends Error {
  code: 'ai_unavailable' | 'rate_limited' | 'timeout' | 'ai_invalid_response'
  status: number

  constructor(code: GeminiError['code'], status: number, message: string) {
    super(message)
    this.code = code
    this.status = status
  }
}

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

/** Calls generateContent and returns the parsed JSON object (not yet validated). */
export async function generateStructured(
  request: ParserRequest,
  apiKey: string,
  config: GeminiConfiguration,
  fetchImpl: typeof fetch = fetch,
): Promise<unknown> {
  const generationConfig: Record<string, unknown> = {
    temperature: config.temperature,
    maxOutputTokens: config.maxOutputTokens,
    responseMimeType: 'application/json',
    responseSchema: responseSchema(request),
  }
  if (config.thinkingLevel) generationConfig.thinkingConfig = { thinkingLevel: config.thinkingLevel }

  const body = JSON.stringify({
    systemInstruction: { parts: [{ text: systemInstruction(request.task) }] },
    contents: [{ role: 'user', parts: [{ text: userPrompt(request) }] }],
    generationConfig,
  })
  const url = `${config.endpoint}/models/${encodeURIComponent(config.model)}:generateContent`

  let attempt = 0
  while (true) {
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(), config.timeoutMs)
    let response: Response
    try {
      response = await fetchImpl(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
        body,
        signal: controller.signal,
      })
    } catch (error) {
      clearTimeout(timer)
      const aborted = error instanceof Error && error.name === 'AbortError'
      if (attempt < config.maxRetries) {
        attempt += 1
        await sleep(400 * 2 ** attempt)
        continue
      }
      throw aborted
        ? new GeminiError('timeout', 504, 'Gemini did not answer in time.')
        : new GeminiError('ai_unavailable', 503, 'Gemini could not be reached.')
    }
    clearTimeout(timer)

    if (response.ok) {
      const json = await response.json()
      const text = extractCandidateText(json)
      if (!text) throw new GeminiError('ai_invalid_response', 502, 'Gemini returned no content.')
      try {
        return JSON.parse(text)
      } catch {
        throw new GeminiError('ai_invalid_response', 502, 'Gemini returned malformed JSON.')
      }
    }

    // Consume the body so the connection can be reused; never log it (may echo input).
    await response.text().catch(() => '')
    const retryable = response.status === 429 || response.status >= 500
    if (retryable && attempt < config.maxRetries) {
      attempt += 1
      const retryAfter = Number(response.headers.get('retry-after'))
      await sleep(Number.isFinite(retryAfter) && retryAfter > 0 ? Math.min(retryAfter, 5) * 1000 : 400 * 2 ** attempt)
      continue
    }
    if (response.status === 429) throw new GeminiError('rate_limited', 429, 'Gemini quota or rate limit reached.')
    throw new GeminiError('ai_unavailable', 503, `Gemini request failed (${response.status}).`)
  }
}
