const friendly = "You're out of free requests for now. Wait a bit and try again, or add another provider or paid key with buddy --setup."

function isRateLimit(status, message) {
  return status === 429 || /rate.?limit|too many requests|quota|insufficient.?quota/i.test(message || "")
}

export default {
  id: "buddy-ratelimit",
  async setup(ctx) {
    await ctx.session.hook("http.response", async (event) => {
      try {
        if (event.response?.status !== 429) return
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
