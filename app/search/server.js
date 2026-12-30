import { appendFileSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs"
import { join } from "node:path"
import { logBuddy } from "../logging.js"

const api = "https://api.keenable.ai"
const busy = "Search is busy right now. Try again in a minute, or add a free Keenable key with buddy --setup."

function connection(keyFile) {
  const fromEnv = (process.env.BUDDY_KEENABLE_KEY ?? "").trimEnd()
  if (fromEnv.startsWith("keen_")) return { origin: api, key: fromEnv }
  try {
    const value = readFileSync(keyFile, "utf8").trimEnd()
    return { origin: api, key: value.startsWith("keen_") ? value : null }
  } catch (error) {
    if (error.code === "ENOENT") {
      const test = URL.parse(process.env.BUDDY_TEST_KEENABLE_ORIGIN ?? "")
      if (test?.hostname === "127.0.0.1" && ["http:", "https:"].includes(test.protocol)) {
        return { origin: test.origin, key: null }
      }
    } else {
      logBuddy("DEBUG", `buddy web search reading Keenable key ${keyFile}`, error)
    }
    return { origin: api, key: null }
  }
}

function retryDeadline(header) {
  const now = Date.now()
  if (/^\d+$/.test(header ?? "")) return Math.min(Number.MAX_SAFE_INTEGER, now + Number(header) * 1000)
  const date = /[a-z]/i.test(header ?? "") ? Date.parse(header) : NaN
  return Number.isFinite(date) ? date : now + 60_000
}

// A separate marker per deadline lets concurrent buddy windows honor every
// Retry-After, even if a shorter one arrives after a longer one.
function coolingDown(cacheDir) {
  const now = Date.now()
  for (const name of readdirSync(cacheDir)) {
    const match = /^keenable-until-(\d+)$/.exec(name)
    if (!match) continue
    if (Number(match[1]) > now) return true
    rmSync(join(cacheDir, name), { force: true })
  }
  return false
}

async function keenable(origin, key, query, signal) {
  const headers = { "Content-Type": "application/json" }
  if (key) headers["X-API-Key"] = key
  else headers["X-Keenable-Title"] = "buddy"

  const response = await fetch(origin + (key ? "/v1/search" : "/v1/search/public"), {
    method: "POST",
    headers,
    body: JSON.stringify({ query, max_results: 8 }),
    signal,
    redirect: "error",
  })
  if (!response.ok) {
    const retryAt = response.status === 429 ? retryDeadline(response.headers.get("Retry-After")) : 0
    void response.body?.cancel().catch((error) => logBuddy("DEBUG", "buddy web search cancelling a failed search response", error))
    return { failure: `http-${response.status}`, retryAt }
  }

  const text = await response.text()
  try {
    const reply = JSON.parse(text)
    const results = reply.results.map(({ url, title, snippet, description }) => {
      if (typeof url !== "string" || !URL.canParse(url) ||
          [title, snippet, description].some(value => value != null && typeof value !== "string")) {
        throw new Error("Invalid search result")
      }
      return { url, title: title ?? undefined, content: snippet || description || "", time: {} }
    })
    return { results }
  } catch (error) {
    logBuddy("DEBUG", "buddy web search parsing the Keenable reply", error)
    return { failure: "malformed" }
  }
}

async function searchKeenable(keyFile, cacheDir, query, signal) {
  if (coolingDown(cacheDir)) return { failure: "cooldown" }
  const { origin, key } = connection(keyFile)
  const timeout = AbortSignal.timeout(10_000)
  const requestSignal = AbortSignal.any([signal, timeout])
  let credential = key
  let failure = "none"
  let result
  try {
    result = await keenable(origin, credential, query, requestSignal)
    if (credential && ["http-401", "http-402"].includes(result.failure)) {
      failure = result.failure
      credential = null
      result = await keenable(origin, credential, query, requestSignal)
    }
  } catch (error) {
    if (signal.aborted) throw error
    logBuddy("DEBUG", "buddy web search Keenable request failed", error)
    return { failure: timeout.aborted ? "timeout" : "network" }
  }
  if (result.failure) {
    if (result.retryAt > Date.now()) writeFileSync(join(cacheDir, `keenable-until-${result.retryAt}`), "")
    return result
  }
  return { results: result.results, backend: credential ? "keenable-keyed" : "keenable", failure }
}

export default {
  id: "keenable-first",
  setup(ctx) {
    const keyFile = join(process.env.XDG_CONFIG_HOME, "opencode", "keenable-key.txt")
    const logFile = join(process.env.XDG_STATE_HOME, "search-log.txt")
    const cacheDir = process.env.XDG_CACHE_HOME

    return ctx.websearch.transform(registry => registry.add({
      id: "keenable-first",
      name: "Keenable",
      async execute({ query }, { signal }) {
        let backend = "none"
        let failure = "none"
        try {
          const result = await searchKeenable(keyFile, cacheDir, query, signal)
          failure = result.failure
          if (result.results) {
            backend = result.backend
            return result.results
          }
          try {
            const reply = await ctx.websearch.query({ providerID: "tavily", query })
            // The pinned plugin API wraps the provider response in { location, data }.
            const results = reply.data.results
            backend = "tavily"
            return results
          } catch (error) {
            logBuddy("WARN", "buddy web search Tavily fallback failed", error)
            throw new Error(busy)
          }
        } finally {
          appendFileSync(logFile, `${new Date().toISOString()} ${backend} ${signal.aborted ? "cancelled" : failure}\n`)
        }
      },
    }))
  },
}
