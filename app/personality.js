import { readFileSync } from "node:fs"
import { join } from "node:path"
import { logBuddy } from "./logging.js"

export function currentPersonality() {
  try {
    const files = []
    if (process.env.XDG_CONFIG_HOME) files.push(join(process.env.XDG_CONFIG_HOME, "..", "buddy-settings.json"))
    if (process.env.BUDDY_HOME) files.push(join(process.env.BUDDY_HOME, "home", "buddy-settings.json"))
    if (process.env.HOME) files.push(join(process.env.HOME, ".local", "share", "buddy", "home", "buddy-settings.json"))
    if (process.env.LOCALAPPDATA) files.push(join(process.env.LOCALAPPDATA, "buddy", "home", "buddy-settings.json"))
    for (const file of files) {
      try {
        const settings = JSON.parse(readFileSync(file, "utf8"))
        if (settings && typeof settings.personality === "string" && settings.personality.trim()) {
          return settings.personality.trim().toLowerCase()
        }
      } catch (error) {
        if (error?.code !== "ENOENT") logBuddy("DEBUG", `buddy personality reading ${file}`, error)
      }
    }
  } catch (error) {
    logBuddy("DEBUG", "buddy personality lookup", error)
  }
  return "friendly"
}

export function personalityMessage(friendly, bro) {
  return currentPersonality() === "bro" ? bro : friendly
}
