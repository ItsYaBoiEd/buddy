import { mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
import { logBuddy } from "../logging.js"

const appDir = join(fileURLToPath(new URL(".", import.meta.url)), "..")

function preferredIds() {
  try {
    const file = join(appDir, "profile", "opencode-free-models.json")
    const parsed = JSON.parse(readFileSync(file, "utf8"))
    const ids = []
    for (const entry of Array.isArray(parsed) ? parsed : []) {
      const id = String(entry || "").trim().replace(/^opencode\//i, "")
      if (id && !ids.includes(id)) ids.push(id)
    }
    return ids
  } catch (error) {
    logBuddy("DEBUG", "buddy-freemodel reading preferred free models", error)
    return []
  }
}

function modelId(model) {
  return String(model?.id || "").trim().replace(/^opencode\//i, "")
}

function freeSettings() {
  try {
    let home
    if (process.env.XDG_CONFIG_HOME) home = join(process.env.XDG_CONFIG_HOME, "..")
    else if (process.env.BUDDY_HOME) home = join(process.env.BUDDY_HOME, "home")
    else if (process.env.HOME) home = join(process.env.HOME, ".local", "share", "buddy", "home")
    else if (process.env.LOCALAPPDATA) home = join(process.env.LOCALAPPDATA, "buddy", "home")
    if (!home) return
    const settings = JSON.parse(readFileSync(join(home, "buddy-settings.json"), "utf8"))
    return settings?.kind === "opencode-free" ? settings : undefined
  } catch (error) {
    if (error?.code !== "ENOENT") logBuddy("DEBUG", "buddy-freemodel reading buddy-settings.json", error)
  }
  // No readable settings: setup's own check, or a damaged file. Free models are on, so still choose one.
  return {}
}

function hasText(kinds) {
  return Array.isArray(kinds) && kinds.some((kind) => typeof kind === "string" && kind.startsWith("text"))
}

function zeroCost(value) {
  if (typeof value === "number") return value === 0
  return !value || typeof value !== "object" || Object.values(value).every(zeroCost)
}

function isFreeModel(model) {
  if (!model || !modelId(model)) return false
  if (model.enabled === false) return false
  if (model.status === "disabled" || model.status === "deprecated") return false
  if (model.type !== undefined && model.type !== "chat") return false
  if (!hasText(model.capabilities?.input) || !hasText(model.capabilities?.output)) return false
  return Array.isArray(model.cost) && model.cost.length > 0 && model.cost.every(zeroCost)
}

function stateFile(name) {
  const base = process.env.XDG_STATE_HOME || (process.env.HOME ? join(process.env.HOME, ".local", "state") : "")
  return base ? join(base, "opencode", name) : ""
}

function readState(file) {
  try {
    return JSON.parse(readFileSync(file, "utf8"))
  } catch (error) {
    if (error?.code !== "ENOENT") logBuddy("DEBUG", `buddy-freemodel reading ${file}`, error)
  }
}

function writeState(file, value) {
  const temp = `${file}.${process.pid}.${Date.now()}.tmp`
  try {
    mkdirSync(dirname(file), { recursive: true })
    writeFileSync(temp, JSON.stringify(value), "utf8")
    renameSync(temp, file)
  } catch (error) {
    try { rmSync(temp, { force: true }) } catch (cleanupError) {
      logBuddy("DEBUG", `buddy-freemodel cleaning up ${temp}`, cleanupError)
    }
    logBuddy("WARN", `buddy-freemodel writing ${file}`, error)
  }
}

function recordModel(model) {
  const file = stateFile("buddy-free-model.json")
  if (file && readState(file)?.model !== model) writeState(file, { model })
}

// buddy's window never asks for the default: it opens on the last model a person used, else on OpenCode's own first
// one. So buddy's choice goes at the end of that list, where a person's own pick stays ahead of it. It holds ten.
function offerInWindow(ids) {
  const file = stateFile("model.json")
  if (!file) return
  const saved = readState(file) ?? {}
  const recent = Array.isArray(saved.recent) ? saved.recent : []
  const missing = ids.filter((id) => !recent.some((entry) => entry?.providerID === "opencode" && entry.modelID === id))
  if (!missing.length) return
  const added = missing.map((modelID) => ({ providerID: "opencode", modelID }))
  writeState(file, { ...saved, recent: [...recent.slice(0, 10 - added.length), ...added] })
}

// A chat keeps its model and stops answering when that one is gone, also after a switch between the free start and a
// key. Such a chat moves to the model buddy uses now. Returns false while OpenCode's list is not ready yet.
async function moveStuckChats(ctx) {
  const name = (model) => `${model.providerID}/${model.id}`
  const models = (await ctx.model.list())?.data
  const target = (await ctx.model.default())?.data
  if (!Array.isArray(models) || !target) return false
  const usable = new Set(models.filter((model) => model.enabled !== false && !["disabled", "deprecated"].includes(model.status)).map(name))
  if (!usable.has(name(target))) return false
  for (const chat of (await ctx.session.list({ limit: 50 }))?.data ?? []) {
    if (!["opencode", "buddy"].includes(chat.model?.providerID) || usable.has(name(chat.model))) continue
    await ctx.session.switchModel({ sessionID: chat.id, model: { providerID: target.providerID, id: target.id } })
  }
  return true
}

function chatMover(ctx) {
  let timer
  return function check(tries = 10) {
    if (typeof ctx.session?.switchModel !== "function") return
    clearTimeout(timer)
    timer = setTimeout(async () => {
      try {
        if (await moveStuckChats(ctx)) return
      } catch (error) {
        logBuddy("WARN", "buddy-freemodel moving chats to the current model", error)
      }
      if (tries > 1) check(tries - 1)
    }, 300)
    timer.unref?.()
  }
}

function selectDefault(models) {
  const settings = freeSettings()
  if (!settings) return
  const list = models.list("opencode")
  const ids = Array.isArray(list) ? list.filter(isFreeModel).map(modelId) : []
  if (!ids.length) return
  const saved = String(settings.model || "").trim().replace(/^opencode\//i, "")
  const preferred = preferredIds()
  const picked = preferred.find((id) => ids.includes(id)) || (ids.includes(saved) ? saved : ids[0])
  models.default.set("opencode", picked)
  recordModel("opencode/" + picked)
  offerInWindow([picked, ...preferred.filter((id) => id !== picked)])
}

export default {
  id: "buddy-freemodel",
  async setup(ctx) {
    try {
      const moveChats = chatMover(ctx)
      moveChats()
      if (/^(1|true)$/i.test(process.env.OPENCODE_DISABLE_FREE_MODELS)) return
      await ctx.model.transform((models) => {
        try {
          selectDefault(models)
        } catch (error) {
          logBuddy("WARN", "buddy-freemodel choosing the free default", error)
        }
        moveChats()
      })
    } catch (error) {
      logBuddy("WARN", "buddy-freemodel registering the model transform", error)
    }
  },
}
