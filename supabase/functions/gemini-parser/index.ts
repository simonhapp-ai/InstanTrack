// gemini-parser – the only place that talks to Gemini.
//
// POST /functions/v1/gemini-parser
//   { "task": "food_parse", "input": "250g Skyr and a banana" }
//   { "task": "exercise_alternatives", "input": "...", "candidates": ["Bankdrücken", ...] }
//   { "task": "explain", "input": "Warum wachsen Muskeln?", "candidates": ["<article title>", ...] }
//   { "task": "onboarding_profile", "input": "Ich bin 31, trainiere 4x im Gym …", "candidates": ["Bench Press", ...] }
//   { "task": "exercise_change", "input": "LIFE FITNESS CHEST PRESS", "candidates": ["Bench Press", ...] }
//   { "task": "machine_photo", "input": "<text read on the device>", "candidates": [...], "image": "<base64 JPEG>" }
//     (scaled down, faces hidden and metadata dropped on the device; only with the user's consent)
// -> { "success": true, "task": "...", "model": "...", "result": { ... } }
// -> { "success": false, "error": { "code": "...", "message": "..." } }
//
// Auth: signed-in users only (auth: 'user'). Not a generic proxy: fixed tasks,
// fixed prompts, size limits, structured output and server-side validation.

import { fromSupabaseUrl, withSupabase } from 'npm:@supabase/server@1'
import { GeminiError, generateStructured, loadConfiguration } from './gemini.ts'
import {
  RateLimiter,
  validateAlternativesResult,
  validateExerciseChangeResult,
  validateExplainResult,
  LIMITS,
  validateFoodResult,
  validateMachinePhotoResult,
  validateOnboardingResult,
  validateRequest,
} from './validate.ts'

const config = loadConfiguration((key) => Deno.env.get(key))
const limiter = new RateLimiter(Number(Deno.env.get('GEMINI_USER_RATE_LIMIT') || 20), 60_000)

function failure(status: number, code: string, message: string): Response {
  return Response.json({ success: false, error: { code, message } }, { status })
}

export default {
  fetch: withSupabase(
    {
      auth: 'user',
      issuer: fromSupabaseUrl(Deno.env.get('SUPABASE_URL')!),
      errors: { detailed: false },
    },
    async (req, ctx) => {
      if (req.method !== 'POST') return failure(405, 'method_not_allowed', 'Use POST.')

      const userId = ctx.userClaims?.id
      if (!userId) return failure(401, 'unauthorized', 'Sign in to use AI input.')

      const length = Number(req.headers.get('content-length') ?? 0)
      if (length > LIMITS.maxPhotoBody) return failure(413, 'invalid_request', 'Request is too large.')

      let text: string
      let body: unknown
      try {
        text = await req.text()
        if (text.length > LIMITS.maxPhotoBody) return failure(413, 'invalid_request', 'Request is too large.')
        body = JSON.parse(text)
      } catch {
        return failure(400, 'invalid_request', 'Body must be JSON.')
      }
      const parsed = validateRequest(body)
      if (!parsed.ok) return failure(400, 'invalid_request', parsed.error)
      const request = parsed.value
      // Only a machine photo may be large; every text task stays small.
      if (request.task !== 'machine_photo' && text.length > LIMITS.maxTextBody) {
        return failure(413, 'invalid_request', 'Request is too large.')
      }

      if (!limiter.allow(userId)) return failure(429, 'rate_limited', 'Too many AI requests. Try again in a minute.')

      const apiKey = Deno.env.get('GEMINI_API_KEY')
      if (!apiKey) return failure(503, 'ai_unavailable', 'AI input is not configured.')

      try {
        const { model, raw } = await generateStructured(request, apiKey, config)
        const result = request.task === 'food_parse'
          ? validateFoodResult(raw)
          : request.task === 'explain'
            ? validateExplainResult(raw, request.candidates ?? [])
            : request.task === 'onboarding_profile'
              ? validateOnboardingResult(raw, request.candidates ?? [], request.input)
              : request.task === 'exercise_change'
                ? validateExerciseChangeResult(raw, request.candidates ?? [])
                : request.task === 'machine_photo'
                  ? validateMachinePhotoResult(raw, request.candidates ?? [])
                  : validateAlternativesResult(raw, request.candidates ?? [])
        if (!result.ok) return failure(502, 'ai_invalid_response', result.error)
        return Response.json({ success: true, task: request.task, model, result: result.value })
      } catch (error) {
        if (error instanceof GeminiError) return failure(error.status, error.code, error.message)
        console.error('gemini-parser: unexpected error', error instanceof Error ? error.name : 'unknown')
        return failure(500, 'internal_error', 'Something went wrong.')
      }
    },
  ),
}
