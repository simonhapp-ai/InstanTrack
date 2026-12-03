// Minimal Gemini REST client with timeout, retry/backoff, model fallback and structured output.
// The API key is read from the GEMINI_API_KEY function secret – never from the app.

import { extractCandidateText, responseSchema, systemInstruction, userPrompt } from './validate.ts'
import type { ParserRequest } from './validate.ts'

export interface GeminiConfiguration {
  /** Central model choice. Override with the GEMINI_MODEL secret without redeploying code. */
  model: string
  /**
   * Used once when the primary model is overloaded (503) or out of quota (429).
   * Separate models have separate free-tier quotas. Empty string disables the fallback.
   */
  fallbackModel: string
  maxOutputTokens: number
  temperature: number
  timeoutMs: number
  /** Shorter timeout for the primary model when a fallback exists, so a stalled model can't block the user. */
  primaryTimeoutMs: number
  /**
   * Retries for overload/network errors on the *last* model only – with a fallback configured,
   * an overloaded primary is skipped immediately. Quota errors (429) are never retried.
   */
  maxRetries: number
  /** Thinking level (Gemini 3.x); empty string omits it. Dropped automatically if a model rejects it. */
  thinkingLevel: string
  endpoint: string
}

export function loadConfiguration(env: (key: string) => string | undefined): GeminiConfiguration {
  return {
    // Measured 2026-11-30 with a free-tier key: gemini-3.8-flash was overloaded (503) / out of
    // quota (429); gemini-3.1-flash-lite answered in ~2.3 s, gemini-2.5-flash-lite in ~0.7 s.
    model: env('GEMINI_MODEL') || 'gemini-3.1-flash-lite',
    fallbackModel: env('GEMINI_FALLBACK_MODEL') ?? 'gemini-2.5-flash-lite',
    maxOutputTokens: Number(env('GEMINI_MAX_OUTPUT_TOKENS') || 1024),
    temperature: Number(env('GEMINI_TEMPERATURE') || 0.1),
    timeoutMs: Number(env('GEMINI_TIMEOUT_MS') || 12000),
    primaryTimeoutMs: Number(env('GEMINI_PRIMARY_TIMEOUT_MS') || 4500),
    maxRetries: Number(env('GEMINI_MAX_RETRIES') || 1),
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

/** Gemini 3 models take `thinkingLevel`; 1.x/2.x models don't (2.5 uses a token budget instead). */
export const supportsThinkingLevel = (model: string) => !/^gemini-[12]\./.test(model)

/** Errors that another model might not have (overload, quota, timeout). */
const canFallBack = (error: unknown) =>
  error instanceof GeminiError && (error.code === 'ai_unavailable' || error.code === 'rate_limited' || error.code === 'timeout')

/**
 * Calls generateContent and returns the parsed JSON object (not yet validated)
 * together with the model that produced it.
 */
export async function generateStructured(
  request: ParserRequest,
  apiKey: string,
  config: GeminiConfiguration,
  fetchImpl: typeof fetch = fetch,
): Promise<{ model: string; raw: unknown }> {
  const models = [config.model, config.fallbackModel].filter((model, index, all) => model && all.indexOf(model) === index)
  for (const [index, model] of models.entries()) {
    try {
      const isLast = index === models.length - 1
      const retries = isLast ? config.maxRetries : 0
      // A photo takes longer to look at than a sentence to read.
      const baseTimeout = request.task === 'machine_photo' ? Math.max(config.timeoutMs, 15_000) : config.timeoutMs
      const primaryTimeout = request.task === 'machine_photo' ? Math.max(config.primaryTimeoutMs, 9_000) : config.primaryTimeoutMs
      const timeoutMs = isLast ? baseTimeout : Math.min(baseTimeout, primaryTimeout)
      const thinkingLevel = supportsThinkingLevel(model) ? config.thinkingLevel : ''
      return { model, raw: await callModel(model, thinkingLevel, retries, timeoutMs, request, apiKey, config, fetchImpl) }
    } catch (error) {
      if (index < models.length - 1 && canFallBack(error)) continue
      throw error
    }
  }
  throw new GeminiError('ai_unavailable', 503, 'No Gemini model configured.')
}

async function callModel(
  model: string,
  initialThinkingLevel: string,
  maxRetries: number,
  timeoutMs: number,
  request: ParserRequest,
  apiKey: string,
  config: GeminiConfiguration,
  fetchImpl: typeof fetch,
): Promise<unknown> {
  const makeBody = (thinkingLevel: string) => {
    const generationConfig: Record<string, unknown> = {
      temperature: config.temperature,
      maxOutputTokens: config.maxOutputTokens,
      responseMimeType: 'application/json',
      responseSchema: responseSchema(request),
    }
    if (thinkingLevel) generationConfig.thinkingConfig = { thinkingLevel }
    return JSON.stringify({
      systemInstruction: { parts: [{ text: systemInstruction(request.task) }] },
      contents: [{
        role: 'user',
        parts: request.image
          ? [{ inlineData: { mimeType: 'image/jpeg', data: request.image } }, { text: userPrompt(request) }]
          : [{ text: userPrompt(request) }],
      }],
      generationConfig,
    })
  }
  const url = `${config.endpoint}/models/${encodeURIComponent(model)}:generateContent`

  let thinkingLevel = initialThinkingLevel
  let body = makeBody(thinkingLevel)
  let attempt = 0
  while (true) {
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(), timeoutMs)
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
      if (attempt < maxRetries) {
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
    // Quota errors don't recover within seconds – fail fast (the caller may try another model).
    if (response.status === 429) throw new GeminiError('rate_limited', 429, 'Gemini quota or rate limit reached.')
    // A model that doesn't know thinkingConfig answers 400: try once without it.
    if (response.status === 400 && thinkingLevel) {
      thinkingLevel = ''
      body = makeBody(thinkingLevel)
      continue
    }
    if (response.status >= 500 && attempt < maxRetries) {
      attempt += 1
      await sleep(400 * 2 ** attempt)
      continue
    }
    throw new GeminiError('ai_unavailable', 503, `Gemini request failed (${response.status}).`)
  }
}
