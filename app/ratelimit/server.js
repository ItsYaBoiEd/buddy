const friendly = "You're out of free requests for now. Wait a bit and try again, or add another provider or paid key with buddy --setup."

function isRateLimit(status, message) {
  return status === 429 || /rate.?limit|too many requests|quota|insufficient.?quota/i.test(message || "")
}

export default {
  id: "buddy-ratelimit",
  async setup(ctx) {
    const warned = new Set()
    await ctx.session.hook("http.response", async (event) => {
      try {
        const status = event.response?.status
        if (status >= 200 && status < 300 && event.sessionID) {
          const rawRemaining = event.response.headers.get("x-ratelimit-remaining-requests") ?? event.response.headers.get("x-ratelimit-remaining")
          const remaining = rawRemaining == null ? NaN : Number(rawRemaining)
          if (Number.isFinite(remaining) && remaining <= 5 && !warned.has(event.sessionID)) {
            warned.add(event.sessionID)
            try {
              await ctx.session.synthetic({
                sessionID: event.sessionID,
                text: "Heads up: you're close to the free limit. Type /models to switch to another free model, or run buddy --setup to add another key.",
              })
            } catch {}
          }
          return
        }
        if (status !== 429) return
        const headers = new Headers(event.response.headers)
        headers.set("content-type", "application/json")
        headers.delete("content-length")
        headers.delete("content-encoding")
        const body = JSON.stringify({
          error: { message: friendly, type: "rate_limit_error", code: "rate_limit_exceeded" },
        })
        event.response = new Response(body, { status: 429, headers })
      } catch {}
    })
    return ctx.session.hook("retry", async (event) => {
      const status = event.error?.status
      const message = `${event.error?.type ?? ""} ${event.error?.message ?? ""}`
      if (isRateLimit(status, message)) event.decision = { retry: false }
    })
  },
}
