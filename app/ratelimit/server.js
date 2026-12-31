import { mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { logBuddy } from "../logging.js"
import { personalityMessage } from "../personality.js"

const friendly = "You're out of free requests for now. Wait a bit and try again, or on your PC run buddy --models to switch to another free model, or buddy --setup to add another provider or paid key."
const friendlyBro = "BRO. We burned through the whole fuckin' thing. We're broke broke. buddy --models, let's go scam a free tier off someone else."
const friendlyBroSoft = "Alright bro, we've used up the free requests on this one. On your PC run buddy --models to switch to another free model, or buddy --setup to add another provider or paid key."
const serverError = ["server_error", "service_error", "The AI service had a problem on its side. Wait a minute and try again. If it keeps happening, on your PC run buddy --models to switch provider, or buddy --status.", "Their server's on its ass, bro. Not us. We're beautiful. Give it a minute, or on your PC run buddy --models to switch provider.", "The AI service is having a moment on their side, bro. Give it a minute, or on your PC run buddy --models to switch provider."]

function isRateLimit(status, message) {
  return status === 429 || /rate.?limit|too many requests|quota|insufficient.?quota/i.test(message || "")
}

function usageFile() {
  try {
    const base = process.env.XDG_STATE_HOME || (process.env.HOME ? join(process.env.HOME, ".local", "state") : "")
    if (!base) return ""
    return join(base, "opencode", "buddy-usage.json")
  } catch (error) {
    logBuddy("WARN", "buddy-ratelimit resolving usage cache path", error)
    return ""
  }
}

function recordUsage(patch) {
  const file = usageFile()
  if (!file) return
  const temp = `${file}.${process.pid}.${Date.now()}.tmp`
  try {
    let previous = {}
    try { previous = JSON.parse(readFileSync(file, "utf8")) } catch (error) {
      if (error?.code !== "ENOENT") logBuddy("DEBUG", `buddy-ratelimit reading ${file}`, error)
    }
    const next = { ...previous, ...patch, updated: Date.now() }
    for (const key of Object.keys(next)) if (next[key] === undefined) delete next[key]
    mkdirSync(dirname(file), { recursive: true })
    writeFileSync(temp, JSON.stringify(next), "utf8")
    renameSync(temp, file)
  } catch (error) {
    try { rmSync(temp, { force: true }) } catch (cleanupError) {
      logBuddy("DEBUG", `buddy-ratelimit cleaning up ${temp}`, cleanupError)
    }
    logBuddy("WARN", `buddy-ratelimit writing ${file}`, error)
  }
}

function headerNumber(headers, names) {
  if (!headers || typeof headers.get !== "function") return undefined
  for (const name of names) {
    const raw = headers.get(name)
    if (raw === null || raw === undefined || raw === "") continue
    const value = Number(raw)
    if (Number.isFinite(value)) return value
  }
  return undefined
}

function headerText(headers, names) {
  if (!headers || typeof headers.get !== "function") return undefined
  for (const name of names) {
    const raw = headers.get(name)
    if (raw !== null && raw !== undefined && raw !== "") return String(raw)
  }
  return undefined
}

function requestHost(event) {
  try { return new URL(event.request?.url ?? "").host || undefined } catch (error) {
    logBuddy("DEBUG", "buddy-ratelimit reading the request host", error)
    return undefined
  }
}

function settingsFile() {
  try {
    if (process.env.XDG_CONFIG_HOME) return join(process.env.XDG_CONFIG_HOME, "..", "buddy-settings.json")
    if (process.env.BUDDY_HOME) return join(process.env.BUDDY_HOME, "home", "buddy-settings.json")
    if (process.env.HOME) return join(process.env.HOME, ".local", "share", "buddy", "home", "buddy-settings.json")
    if (process.env.LOCALAPPDATA) return join(process.env.LOCALAPPDATA, "buddy", "home", "buddy-settings.json")
  } catch (error) {
    logBuddy("WARN", "buddy-ratelimit resolving the settings path", error)
  }
  return ""
}

function addHost(hosts, base) {
  if (typeof base !== "string" || !base) return
  try { hosts.add(new URL(base).host.toLowerCase()) } catch (error) {
    logBuddy("DEBUG", "buddy-ratelimit parsing a provider baseURL", error)
  }
}

function providerHosts() {
  const hosts = new Set()
  const configDir = process.env.XDG_CONFIG_HOME ? join(process.env.XDG_CONFIG_HOME, "opencode") : ""
  if (configDir) {
    try {
      const config = JSON.parse(readFileSync(join(configDir, "opencode.json"), "utf8"))
      const providers = config.providers || config.provider || {}
      for (const provider of Object.values(providers || {})) {
        addHost(hosts, provider?.settings?.baseURL || provider?.options?.baseURL || provider?.options?.baseUrl)
      }
    } catch (error) {
      if (error?.code !== "ENOENT") logBuddy("WARN", "buddy-ratelimit reading provider hosts from opencode.json", error)
    }
  }
  if (hosts.size === 0) {
    // User edits can leave opencode.json unreadable; setup's saved provider URL is still a safe host to translate.
    try {
      const file = settingsFile()
      if (file) {
        const settings = JSON.parse(readFileSync(file, "utf8"))
        addHost(hosts, settings?.baseURL)
      }
    } catch (error) {
      if (error?.code !== "ENOENT") logBuddy("WARN", "buddy-ratelimit reading the fallback provider host from buddy-settings.json", error)
    }
  }
  return hosts
}

function responseHost(response) {
  try {
    const url = response && typeof response.url === "string" ? response.url : ""
    if (!url) return ""
    return new URL(url).host.toLowerCase()
  } catch (error) {
    logBuddy("DEBUG", "buddy-ratelimit parsing the response URL", error)
    return ""
  }
}

function replaceBody(event, status, type, code, message) {
  const headers = new Headers(event.response.headers)
  headers.set("content-type", "application/json")
  headers.delete("content-length")
  headers.delete("content-encoding")
  const body = JSON.stringify({ error: { message, type, code } })
  event.response = new Response(body, { status, headers })
}

const translations = new Map([
  [401, ["authentication_error", "invalid_api_key", "Your AI key was rejected. On your PC run buddy --setup to check or replace the key.", "Nah this key is cooked, bro. Fully cooked. buddy --setup, go again.", "Bro, that key's not working. On your PC run buddy --setup to check or replace it."]],
  [403, ["permission_error", "invalid_api_key", "The AI service refused this key. On your PC run buddy --setup to check or replace the key.", "Nah this key is cooked, bro. Fully cooked. buddy --setup, go again.", "Bro, that key isn't working here. On your PC run buddy --setup to check or replace it."]],
  [402, ["insufficient_credits", "payment_required", "This AI service needs credit or payment to continue. On your PC run buddy --setup to switch to a free provider or add another key.", "BRO. We burned through the whole fuckin' thing. We're broke broke. buddy --models, let's go scam a free tier off someone else.", "Alright bro, this AI service needs credit or payment to keep going. On your PC run buddy --setup to switch to a free provider or add another key."]],
  [500, serverError],
  [502, serverError],
  [503, serverError],
  [504, serverError],
])

export default {
  id: "buddy-ratelimit",
  async setup(ctx) {
    const warned = new Set()
    await ctx.session.hook("http.response", async (event) => {
      try {
        const response = event?.response
        const status = response?.status
        if (!response || typeof status !== "number") return
        const requestUrl = event?.request?.url
        if (!requestUrl) return
        let host = ""
        try { host = new URL(requestUrl).host.toLowerCase() } catch (error) {
          logBuddy("DEBUG", "buddy-ratelimit parsing the request URL", error)
          return
        }
        const allowedHosts = providerHosts()
        const finalHost = responseHost(response)
        if (allowedHosts.size === 0 || (!allowedHosts.has(host) && !(finalHost && allowedHosts.has(finalHost)))) return
        const headers = response.headers
        if (status >= 200 && status < 300) {
          const remaining = headerNumber(headers, ["x-ratelimit-remaining-requests", "x-ratelimit-remaining"])
          const limit = headerNumber(headers, ["x-ratelimit-limit-requests", "x-ratelimit-limit"])
          const remainingTokens = headerNumber(headers, ["x-ratelimit-remaining-tokens"])
          const limitTokens = headerNumber(headers, ["x-ratelimit-limit-tokens"])
          const resetRequests = headerText(headers, ["x-ratelimit-reset-requests", "x-ratelimit-reset"])
          if ([remaining, limit, remainingTokens, limitTokens, resetRequests].some((value) => value !== undefined)) {
            recordUsage({ host: requestHost(event), remainingRequests: remaining, limitRequests: limit, remainingTokens, limitTokens, resetRequests, status })
          }
          if (event.sessionID && Number.isFinite(remaining) && remaining <= 5 && !warned.has(event.sessionID)) {
            warned.add(event.sessionID)
            try {
              await ctx.session.synthetic({
                sessionID: event.sessionID,
                text: personalityMessage(
                  `Heads up: you're close to the free limit (about ${Math.floor(remaining)} requests left on this model). Type /models in buddy to switch models, or on your PC run buddy --models or buddy --status.`,
                  `Heads up bro: you're running low on free requests (about ${Math.floor(remaining)} left on this model). Type /models in buddy to switch models, or on your PC run buddy --models or buddy --status.`,
                ),
              })
            } catch (error) {
              logBuddy("WARN", "buddy-ratelimit posting the low-limit warning", error)
            }
          }
          return
        }
        if (status === 429) {
          recordUsage({
            host: requestHost(event), status,
            remainingRequests: headerNumber(headers, ["x-ratelimit-remaining-requests", "x-ratelimit-remaining"]),
            limitRequests: headerNumber(headers, ["x-ratelimit-limit-requests", "x-ratelimit-limit"]),
            resetRequests: headerText(headers, ["x-ratelimit-reset-requests", "x-ratelimit-reset"]),
          })
          replaceBody(event, 429, "rate_limit_error", "rate_limit_exceeded", personalityMessage(friendly, friendlyBro, friendlyBroSoft))
          return
        }
        const known = translations.get(status)
        if (known) {
          replaceBody(event, status, known[0], known[1], known[3] ? personalityMessage(known[2], known[3], known[4]) : personalityMessage(known[2], known[2]))
          return
        }
        if (status === 400 || status === 404) {
          let text = ""
          try { text = await response.clone().text() } catch (error) {
            logBuddy("DEBUG", "buddy-ratelimit reading the provider error body", error)
          }
          if (status === 404 && /model|not found|no endpoints|does not exist/i.test(text)) {
            replaceBody(event, 404, "model_not_found", "model_not_found", personalityMessage("That model isn't available with this provider right now. On your PC run buddy --models to switch to another free model, or buddy --setup to check your provider.", "That model's not here, bro. buddy --models to pick another one.", "That model's not available on this provider, bro. Run buddy --models to pick another one."))
          } else if (status === 400 && /context.?length|maximum context|too many tokens|context_length_exceeded|prompt is too long|input is too long/i.test(text)) {
            replaceBody(event, 400, "invalid_request_error", "context_length_exceeded", personalityMessage("This chat is too long for this model. Start a new chat with /new, or switch to another model with /models. On your PC, buddy --models shows other free options.", "Bro I don't even remember how this started. /new. Clean slate. I love you.", "Bro, this chat's got too long for this model. Start a new chat with /new, or switch to another model with /models."))
          }
        }
      } catch (error) {
        logBuddy("WARN", "buddy-ratelimit handling an HTTP response", error)
      }
    })
    return ctx.session.hook("retry", async (event) => {
      try {
        const status = event.error?.status
        const message = `${event.error?.type ?? ""} ${event.error?.message ?? ""}`
        if (isRateLimit(status, message)) { event.decision = { retry: false }; return }
        if (status === 401 || status === 403 || status === 402) {
          if (event.error && typeof event.error.message === "string") {
            try {
              event.error.message = status === 402
                ? personalityMessage("This AI service needs credit or payment. Run buddy --setup on your PC to switch provider or add a key.", "BRO. We're broke broke. buddy --setup, switch provider or add a key.", "Alright bro, this AI service needs credit or payment. Run buddy --setup on your PC to switch provider or add a key.")
                : personalityMessage("Your AI key was rejected. Run buddy --setup on your PC to check or replace the key.", "Nah this key is cooked, bro. Fully cooked. buddy --setup, go again.", "Bro, that key's not working. Run buddy --setup on your PC to check or replace it.")
            } catch (error) {
              logBuddy("DEBUG", "buddy-ratelimit rewriting an error message", error)
            }
          }
          event.decision = { retry: false }
          return
        }
        if (event.error && typeof event.error.message === "string" && /fetch failed|ECONNREFUSED|ENOTFOUND|ETIMEDOUT|network|socket hang up/i.test(event.error.message)) {
          try { event.error.message = personalityMessage("Couldn't reach the AI service. Check your internet connection and try again. If it keeps happening, run buddy --doctor on your PC.", "Bro there's no internet. What do you want me to do, guess? Sort your wifi. Still broken? Run buddy --doctor on your PC.", "Bro, can't reach the internet. Check your wifi and try again. Still broken? Run buddy --doctor on your PC.") } catch (error) {
            logBuddy("DEBUG", "buddy-ratelimit rewriting a network error message", error)
          }
          event.decision = { retry: false }
        }
      } catch (error) {
        logBuddy("WARN", "buddy-ratelimit handling a retry decision", error)
      }
    })
  },
}
