// Runs with `node --test` (Node ≥ 22.18 strips types) and `deno test`.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  RateLimiter,
  extractCandidateText,
  responseSchema,
  validateAlternativesResult,
  validateFoodResult,
  validateRequest,
} from './validate.ts'
import { GeminiError, generateStructured, loadConfiguration } from './gemini.ts'

test('accepts a valid food_parse request and trims input', () => {
  const result = validateRequest({ task: 'food_parse', input: '  250g Skyr und eine Banane ' })
  assert.deepEqual(result, { ok: true, value: { task: 'food_parse', input: '250g Skyr und eine Banane' } })
})

test('rejects unknown tasks, extra fields, empty and oversized input', () => {
  assert.equal(validateRequest({ task: 'proxy', input: 'x' }).ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: 'x', url: 'https://evil' }).ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: '   ' }).ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: 'a'.repeat(501) }).ok, false)
  assert.equal(validateRequest('not an object').ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: 'x', candidates: ['a'] }).ok, false)
})

test('exercise_alternatives requires a bounded candidate list', () => {
  assert.equal(validateRequest({ task: 'exercise_alternatives', input: 'machine busy' }).ok, false)
  assert.equal(validateRequest({ task: 'exercise_alternatives', input: 'x', candidates: [1] }).ok, false)
  const many = Array.from({ length: 81 }, (_, i) => `Exercise ${i}`)
  assert.equal(validateRequest({ task: 'exercise_alternatives', input: 'x', candidates: many }).ok, false)
  const result = validateRequest({ task: 'exercise_alternatives', input: 'x', candidates: ['Bench Press', 'Bench Press'] })
  assert.ok(result.ok)
  assert.deepEqual(result.ok && result.value.candidates, ['Bench Press'])
})

test('schema restricts exercise names to the candidates', () => {
  const schema = responseSchema({ task: 'exercise_alternatives', input: 'x', candidates: ['Bench Press'] }) as any
  assert.deepEqual(schema.properties.alternatives.items.properties.exercise.enum, ['Bench Press'])
})

test('validates food items and drops nutrition values', () => {
  const result = validateFoodResult({
    items: [
      { name: 'Skyr', quantity: 250, unit: 'g', calories: 170 },
      { name: 'Banana', amount: '1', unit: 'piece' },
    ],
  })
  assert.ok(result.ok)
  assert.deepEqual(result.ok && result.value.items, [
    { name: 'Skyr', quantity: 250, unit: 'g' },
    { name: 'Banana', quantity: 1, unit: 'piece' },
  ])
})

test('rejects malformed, missing and invalid food values', () => {
  assert.equal(validateFoodResult(null).ok, false)
  assert.equal(validateFoodResult({}).ok, false)
  assert.equal(validateFoodResult({ items: [] }).ok, false)
  assert.equal(validateFoodResult({ items: [{ quantity: 1, unit: 'g' }] }).ok, false)
  assert.equal(validateFoodResult({ items: [{ name: 'Skyr', quantity: -5, unit: 'g' }] }).ok, false)
  assert.equal(validateFoodResult({ items: [{ name: 'Skyr', quantity: 5, unit: 'bucket' }] }).ok, false)
})

test('alternatives keep only known candidates', () => {
  const result = validateAlternativesResult(
    { alternatives: [
      { exercise: 'Made Up Press', reason: 'x', confidence: 0.99 },
      { exercise: 'dumbbell bench press', reason: 'similar', confidence: 0.8 },
      { exercise: 'Bench Press', reason: 'bad', confidence: 2 },
    ] },
    ['Dumbbell Bench Press', 'Bench Press'],
  )
  assert.ok(result.ok)
  assert.deepEqual(result.ok && result.value.alternatives.map((a) => a.exercise), ['Dumbbell Bench Press'])
})

test('extracts candidate text', () => {
  assert.equal(extractCandidateText({ candidates: [{ content: { parts: [{ text: '{"a":' }, { text: '1}' }] } }] }), '{"a":1}')
  assert.equal(extractCandidateText({}), null)
})

test('rate limiter allows a bounded number of requests per window', () => {
  const limiter = new RateLimiter(2, 1000)
  assert.equal(limiter.allow('u', 0), true)
  assert.equal(limiter.allow('u', 10), true)
  assert.equal(limiter.allow('u', 20), false)
  assert.equal(limiter.allow('other', 20), true)
  assert.equal(limiter.allow('u', 1500), true)
})

const config = { ...loadConfiguration(() => undefined), maxRetries: 0, timeoutMs: 200 }
const request = { task: 'food_parse' as const, input: '250g Skyr' }

test('generateStructured sends key in header, model from config, and parses JSON', async () => {
  let seenUrl = ''
  let seenKey = ''
  const fakeFetch = (async (url: string, init: RequestInit) => {
    seenUrl = url
    seenKey = (init.headers as Record<string, string>)['x-goog-api-key']
    const body = JSON.parse(String(init.body))
    assert.equal(body.generationConfig.responseMimeType, 'application/json')
    return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: '{"items":[]}' }] } }] }))
  }) as unknown as typeof fetch
  const raw = await generateStructured(request, 'test-key', config, fakeFetch)
  assert.deepEqual(raw, { items: [] })
  assert.ok(seenUrl.includes('/models/gemini-3.8-flash:generateContent'))
  assert.ok(!seenUrl.includes('test-key'), 'key must not be in the URL')
  assert.equal(seenKey, 'test-key')
})

test('generateStructured maps 429 to rate_limited and bad JSON to ai_invalid_response', async () => {
  const limited = (async () => new Response('{}', { status: 429 })) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', config, limited), (e: unknown) => e instanceof GeminiError && e.code === 'rate_limited')

  const garbage = (async () => new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: 'not json' }] } }] }))) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', config, garbage), (e: unknown) => e instanceof GeminiError && e.code === 'ai_invalid_response')
})

test('generateStructured times out', async () => {
  const hanging = ((_url: string, init: RequestInit) => new Promise((_resolve, reject) => {
    init.signal?.addEventListener('abort', () => reject(Object.assign(new Error('aborted'), { name: 'AbortError' })))
  })) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', config, hanging), (e: unknown) => e instanceof GeminiError && e.code === 'timeout')
})
