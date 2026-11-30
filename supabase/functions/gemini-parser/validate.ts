// Pure validation + prompt logic for the gemini-parser function.
// No runtime imports, so it runs under Deno (Edge Functions) and Node (tests).

export const TASKS = ['food_parse', 'exercise_alternatives', 'explain'] as const
export type Task = (typeof TASKS)[number]

export const FOOD_UNITS = ['g', 'ml', 'piece', 'slice', 'serving'] as const
export type FoodUnit = (typeof FOOD_UNITS)[number]

export const LIMITS = {
  maxInputLength: 500,
  maxCandidates: 80,
  maxCandidateLength: 80,
  maxItems: 20,
  maxNameLength: 80,
  maxQuantity: 5000,
  maxAlternatives: 5,
  maxQuestionLength: 300,
  maxAnswerLength: 1500,
  maxRelated: 3,
}

export interface ParserRequest {
  task: Task
  input: string
  candidates?: string[]
}

export interface FoodItem {
  name: string
  quantity: number
  unit: FoodUnit
}

export interface ExplainResult {
  answer: string
  related: string[]
}

export interface ExerciseAlternative {
  exercise: string
  reason: string
  confidence: number
}

export type Result<T> = { ok: true; value: T } | { ok: false; error: string }

const ok = <T>(value: T): Result<T> => ({ ok: true, value })
const fail = <T>(error: string): Result<T> => ({ ok: false, error })

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

/** Validates and normalises the request body. Anything unexpected is rejected. */
export function validateRequest(body: unknown): Result<ParserRequest> {
  if (!isRecord(body)) return fail('Body must be a JSON object.')
  const allowedKeys = new Set(['task', 'input', 'candidates'])
  for (const key of Object.keys(body)) {
    if (!allowedKeys.has(key)) return fail(`Unknown field "${key}".`)
  }
  const { task, input, candidates } = body
  if (typeof task !== 'string' || !(TASKS as readonly string[]).includes(task)) {
    return fail(`"task" must be one of: ${TASKS.join(', ')}.`)
  }
  if (typeof input !== 'string') return fail('"input" must be a string.')
  const trimmed = input.trim()
  if (trimmed.length === 0) return fail('"input" must not be empty.')
  if (trimmed.length > LIMITS.maxInputLength) return fail(`"input" is limited to ${LIMITS.maxInputLength} characters.`)

  if (task === 'explain') {
    if (trimmed.length > LIMITS.maxQuestionLength) return fail(`Questions are limited to ${LIMITS.maxQuestionLength} characters.`)
    const titles: string[] = []
    if (candidates !== undefined) {
      if (!Array.isArray(candidates) || candidates.length > 30) return fail('"candidates" must be an array of at most 30 titles.')
      for (const candidate of candidates) {
        if (typeof candidate !== 'string' || candidate.trim().length === 0 || candidate.length > 120) return fail('Invalid title.')
        if (!titles.includes(candidate.trim())) titles.push(candidate.trim())
      }
    }
    return ok({ task: 'explain', input: trimmed, candidates: titles })
  }

  if (task === 'exercise_alternatives') {
    if (!Array.isArray(candidates) || candidates.length === 0) {
      return fail('"candidates" must be a non-empty array for exercise_alternatives.')
    }
    if (candidates.length > LIMITS.maxCandidates) return fail(`At most ${LIMITS.maxCandidates} candidates.`)
    const clean: string[] = []
    for (const candidate of candidates) {
      if (typeof candidate !== 'string') return fail('Every candidate must be a string.')
      const name = candidate.trim()
      if (name.length === 0 || name.length > LIMITS.maxCandidateLength) return fail('Invalid candidate name.')
      if (!clean.includes(name)) clean.push(name)
    }
    return ok({ task: 'exercise_alternatives', input: trimmed, candidates: clean })
  }
  if (candidates !== undefined) return fail('"candidates" is only allowed for exercise_alternatives.')
  return ok({ task: 'food_parse', input: trimmed })
}

/** Structured-output schema passed to Gemini (OpenAPI subset). */
export function responseSchema(request: ParserRequest): Record<string, unknown> {
  if (request.task === 'explain') {
    const related: Record<string, unknown> = { type: 'STRING' }
    if (request.candidates && request.candidates.length > 0) related.enum = request.candidates
    return {
      type: 'OBJECT',
      properties: {
        answer: { type: 'STRING' },
        related: { type: 'ARRAY', items: related },
      },
      required: ['answer'],
    }
  }
  if (request.task === 'food_parse') {
    return {
      type: 'OBJECT',
      properties: {
        items: {
          type: 'ARRAY',
          items: {
            type: 'OBJECT',
            properties: {
              name: { type: 'STRING' },
              quantity: { type: 'NUMBER' },
              unit: { type: 'STRING', enum: [...FOOD_UNITS] },
            },
            required: ['name', 'quantity', 'unit'],
          },
        },
      },
      required: ['items'],
    }
  }
  return {
    type: 'OBJECT',
    properties: {
      alternatives: {
        type: 'ARRAY',
        items: {
          type: 'OBJECT',
          properties: {
            exercise: { type: 'STRING', enum: request.candidates ?? [] },
            reason: { type: 'STRING' },
            confidence: { type: 'NUMBER' },
          },
          required: ['exercise', 'reason', 'confidence'],
        },
      },
    },
    required: ['alternatives'],
  }
}

export function systemInstruction(task: Task): string {
  if (task === 'explain') {
    return [
      'Du erklärst Trainings-, Ernährungs- und Biologiefragen für Freizeitsportler auf Deutsch.',
      'Antworte kurz (höchstens 120 Wörter), klar, evidenzbasiert und ohne Fachchinesisch.',
      'Keine Diagnosen und keine Behandlungsempfehlungen: Bei Schmerzen oder Verletzungen empfiehl ärztliche oder physiotherapeutische Abklärung.',
      'Erfinde keine Studien und keine exakten Zahlen, wenn du unsicher bist.',
      'Wenn passende Artikel in der Liste stehen, nenne bis zu 3 ihrer Titel exakt in "related".',
    ].join(' ')
  }
  if (task === 'food_parse') {
    return [
      'You extract foods and amounts from a short meal description for a nutrition log.',
      'Return only the foods that were eaten, each with name, quantity and unit.',
      `Allowed units: ${FOOD_UNITS.join(', ')}. Use g or ml when the text gives a weight or volume.`,
      'Use "piece" for countable items (eggs, bananas), "slice" for slices, "serving" if no amount is given (quantity 1).',
      'Keep food names short and in the language of the input. Do not add brands that were not mentioned.',
      'Never output calories, macros or any nutrition values. Never invent foods.',
    ].join(' ')
  }
  return [
    'You help a gym-goer pick an alternative exercise when the planned one is not possible.',
    'Choose up to 5 exercises ONLY from the provided candidate list, most suitable first.',
    'Prefer the same movement pattern and muscle group; respect constraints mentioned by the user (busy equipment, discomfort).',
    'Give a short reason (max 12 words) and a confidence between 0 and 1.',
    'Do not give medical advice and do not suggest weights or sets.',
  ].join(' ')
}

export function userPrompt(request: ParserRequest): string {
  if (request.task === 'food_parse') return request.input
  if (request.task === 'explain') {
    const titles = request.candidates ?? []
    return titles.length > 0 ? `${request.input}\n\nArtikel: ${titles.join(' | ')}` : request.input
  }
  return `${request.input}\n\nCandidates: ${(request.candidates ?? []).join(' | ')}`
}

function toNumber(value: unknown): number | null {
  if (typeof value === 'number' && Number.isFinite(value)) return value
  if (typeof value === 'string' && value.trim() !== '') {
    const parsed = Number(value.replace(',', '.'))
    return Number.isFinite(parsed) ? parsed : null
  }
  return null
}

/** Validates Gemini's JSON for food parsing. Nutrition fields are dropped, never forwarded. */
export function validateFoodResult(raw: unknown): Result<{ items: FoodItem[] }> {
  if (!isRecord(raw)) return fail('Result is not an object.')
  if (!Array.isArray(raw.items)) return fail('Missing "items".')
  if (raw.items.length === 0) return fail('No food items found.')
  const items: FoodItem[] = []
  for (const entry of raw.items.slice(0, LIMITS.maxItems)) {
    if (!isRecord(entry)) return fail('Invalid item.')
    const name = typeof entry.name === 'string' ? entry.name.trim() : ''
    if (name.length === 0 || name.length > LIMITS.maxNameLength) return fail('Invalid item name.')
    const quantity = toNumber(entry.quantity ?? entry.amount)
    if (quantity === null || quantity <= 0 || quantity > LIMITS.maxQuantity) return fail('Invalid item quantity.')
    const unit = typeof entry.unit === 'string' ? entry.unit.trim().toLowerCase() : ''
    if (!(FOOD_UNITS as readonly string[]).includes(unit)) return fail('Invalid item unit.')
    items.push({ name, quantity, unit: unit as FoodUnit })
  }
  return ok({ items })
}

/** Validates an explanation; related titles must come from the offered list. */
export function validateExplainResult(raw: unknown, titles: string[]): Result<ExplainResult> {
  if (!isRecord(raw)) return fail('Result is not an object.')
  const answer = typeof raw.answer === 'string' ? raw.answer.trim() : ''
  if (answer.length === 0) return fail('Missing "answer".')
  if (answer.length > LIMITS.maxAnswerLength) return fail('Answer too long.')
  const allowed = new Map(titles.map((title) => [title.toLowerCase(), title]))
  const related: string[] = []
  for (const entry of Array.isArray(raw.related) ? raw.related : []) {
    const title = typeof entry === 'string' ? allowed.get(entry.trim().toLowerCase()) : undefined
    if (title && !related.includes(title)) related.push(title)
    if (related.length >= LIMITS.maxRelated) break
  }
  return ok({ answer, related })
}

/** Validates alternatives and keeps only names from the candidate list. */
export function validateAlternativesResult(
  raw: unknown,
  candidates: string[],
): Result<{ alternatives: ExerciseAlternative[] }> {
  if (!isRecord(raw)) return fail('Result is not an object.')
  if (!Array.isArray(raw.alternatives)) return fail('Missing "alternatives".')
  const allowed = new Map(candidates.map((name) => [name.toLowerCase(), name]))
  const seen = new Set<string>()
  const alternatives: ExerciseAlternative[] = []
  for (const entry of raw.alternatives) {
    if (!isRecord(entry) || typeof entry.exercise !== 'string') continue
    const canonical = allowed.get(entry.exercise.trim().toLowerCase())
    const confidence = toNumber(entry.confidence)
    if (!canonical || seen.has(canonical) || confidence === null || confidence < 0 || confidence > 1) continue
    seen.add(canonical)
    const reason = typeof entry.reason === 'string' ? entry.reason.trim().slice(0, 140) : ''
    alternatives.push({ exercise: canonical, reason, confidence })
    if (alternatives.length >= LIMITS.maxAlternatives) break
  }
  if (alternatives.length === 0) return fail('No valid alternatives.')
  alternatives.sort((a, b) => b.confidence - a.confidence)
  return ok({ alternatives })
}

/** Extracts the JSON text from a generateContent response. */
export function extractCandidateText(response: unknown): string | null {
  if (!isRecord(response) || !Array.isArray(response.candidates)) return null
  const first = response.candidates[0]
  if (!isRecord(first) || !isRecord(first.content) || !Array.isArray(first.content.parts)) return null
  const text = first.content.parts
    .map((part) => (isRecord(part) && typeof part.text === 'string' ? part.text : ''))
    .join('')
    .trim()
  return text.length > 0 ? text : null
}

/** Simple per-user sliding window. Best effort: state lives per function isolate. */
export class RateLimiter {
  private hits = new Map<string, number[]>()
  private limit: number
  private windowMs: number

  constructor(limit: number, windowMs: number) {
    this.limit = limit
    this.windowMs = windowMs
  }

  allow(key: string, now: number = Date.now()): boolean {
    const recent = (this.hits.get(key) ?? []).filter((t) => now - t < this.windowMs)
    if (recent.length >= this.limit) {
      this.hits.set(key, recent)
      return false
    }
    recent.push(now)
    this.hits.set(key, recent)
    return true
  }
}
