import { appendFileSync, mkdirSync } from "node:fs"
import { dirname, join } from "node:path"

// Append a troubleshooting line to the same home/logs/buddy.log the PowerShell side uses.
// If the log itself cannot be written, say so on stderr instead of silently losing it.
export function logBuddy(level, context, error) {
  let detail = ""
  if (error && typeof error === "object") detail = error.stack || error.message || String(error)
  else if (error !== undefined && error !== null) detail = String(error)
  const message = `${context}${detail ? ": " + detail : ""}`.replace(/[\r\n]+/g, " ").slice(0, 2000)
  try {
    let home = ""
    if (process.env.XDG_CONFIG_HOME) home = dirname(process.env.XDG_CONFIG_HOME)
    else if (process.env.BUDDY_HOME) home = join(process.env.BUDDY_HOME, "home")
    else if (process.env.HOME) home = join(process.env.HOME, ".local", "share", "buddy", "home")
    else if (process.env.LOCALAPPDATA) home = join(process.env.LOCALAPPDATA, "buddy", "home")
    if (!home) throw new Error("no buddy home in environment")
    const file = join(home, "logs", "buddy.log")
    mkdirSync(dirname(file), { recursive: true })
    appendFileSync(file, `${new Date().toISOString()} [${level || "WARN"}] ${message}\n`, "utf8")
  } catch (loggingError) {
    console.error(`buddy: could not write log (${context}): ${loggingError?.message || loggingError}`)
  }
}
