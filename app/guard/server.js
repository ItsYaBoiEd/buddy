import { lookup } from "node:dns/promises"
import { isIP } from "node:net"
import { logBuddy } from "../logging.js"

const cache = new Map()
const CACHE_MS = 60_000

function isPrivateIPv4(ip) {
  const parts = ip.split(".").map(Number)
  if (parts.length !== 4 || parts.some((part) => !Number.isInteger(part) || part < 0 || part > 255)) return true
  const [a, b, c] = parts
  if (a === 0 || a === 10 || a === 127) return true
  if (a === 100 && b >= 64 && b <= 127) return true
  if (a === 169 && b === 254) return true
  if (a === 172 && b >= 16 && b <= 31) return true
  if (a === 192 && b === 0 && (c === 0 || c === 2)) return true
  if (a === 192 && b === 168) return true
  if (a === 198 && (b === 18 || b === 19)) return true
  if (a === 198 && b === 51 && c === 100) return true
  if (a === 203 && b === 0 && c === 113) return true
  if (a >= 224) return true
  return false
}

function isPrivateIPv6(ip) {
  const address = ip.toLowerCase().split("%")[0]
  if (address === "::" || address === "::1") return true
  if (address.startsWith("::ffff:")) return true
  if (address.startsWith("fc") || address.startsWith("fd")) return true
  if (/^fe[89ab]/.test(address)) return true
  if (address.startsWith("ff")) return true
  return false
}

function isPrivateAddress(address) {
  const kind = isIP(String(address || ""))
  if (kind === 4) return isPrivateIPv4(address)
  if (kind === 6) return isPrivateIPv6(address)
  return false
}

function isLocalHostname(hostname) {
  const host = String(hostname || "").replace(/^\[|\]$/g, "").replace(/\.$/, "").toLowerCase()
  if (!host) return true
  if (host === "localhost" || /\b(localhost|local|internal|lan|home|localdomain)$/.test(host)) {
    if (host === "localhost") return true
    if (/\.(localhost|local|internal|lan|home|localdomain)$/.test(host)) return true
  }
  if (isIP(host)) return isPrivateAddress(host)
  return false
}

async function resolveHostnames(host) {
  if (isIP(host)) return [host]
  const cached = cache.get(host)
  if (cached && cached.until > Date.now()) return cached.addresses
  try {
    const records = await lookup(host, { all: true, verbatim: true })
    const addresses = records.map((record) => record.address)
    cache.set(host, { addresses, until: Date.now() + CACHE_MS })
    return addresses
  } catch (error) {
    logBuddy("DEBUG", `buddy guard resolving ${host}`, error)
    return []
  }
}

export async function blockedWebfetchReason(urlText) {
  let url
  try {
    url = new URL(String(urlText))
  } catch {
    return "invalid URL"
  }
  if (!["http:", "https:"].includes(url.protocol)) return "only http and https links can be opened"
  if (url.username || url.password) return "links with a username or password inside the URL are not allowed"
  const host = url.hostname.replace(/^\[|\]$/g, "").replace(/\.$/, "").toLowerCase()
  if (isLocalHostname(host)) return "local or private network addresses are blocked"
  const addresses = await resolveHostnames(host)
  if (addresses.length === 0) return "the host name could not be resolved"
  if (addresses.some(isPrivateAddress)) return "the host name points to a local or private network address"
  return ""
}

export default {
  id: "buddy-guard",
  async setup(ctx) {
    if (!ctx.permission || typeof ctx.permission.hook !== "function") {
      logBuddy("WARN", "buddy guard permission hook is unavailable")
      return
    }
    await ctx.permission.hook("evaluate", async (event) => {
      try {
        if (!event || event.action !== "webfetch" || event.effect === "deny") return
        const resources = Array.isArray(event.resources) ? event.resources : (typeof event.resource === "string" ? [event.resource] : [])
        for (const resource of resources) {
          if (typeof resource !== "string") continue
          const reason = await blockedWebfetchReason(resource)
          if (reason) {
            event.effect = "deny"
            event.message = `Buddy blocked this web fetch: ${reason}.`
            return
          }
        }
      } catch (error) {
        logBuddy("WARN", "buddy guard checking a web fetch", error)
      }
    })
  },
}
