// Only this fixture redirects requests to the fixed API host. The app always
// sees the real destination when it has a key file, even an invalid one.
import { pathToFileURL } from "node:url"

const realFetch = globalThis.fetch
const stub = process.env.SEARCH_FIXTURE_ORIGIN
globalThis.fetch = (input, init) => {
  const url = new URL(input instanceof Request ? input.url : input)
  if (url.origin === "https://api.keenable.ai") {
    return realFetch(stub + "/fixed" + url.pathname, init)
  }
  if (url.hostname !== "127.0.0.1") throw new Error("Unexpected external request in fixture")
  return realFetch(input, init)
}

export default {
  id: "search-fixture",
  async setup(ctx) {
    await ctx.websearch.transform(registry => {
      registry.add({
        id: "tavily",
        name: "Fixture Tavily",
        async execute({ query }) {
          if (query === "fixture-both-fail") throw new Error("Fixture Tavily unavailable")
          return [{ url: "https://t.example/", content: query, time: { published: 1234 } }]
        },
      })
      // The HTTP API masks provider exceptions. Observe execute's message
      // directly for this one assertion, using the same real query adapter.
      registry.add({
        id: "fixture-error",
        name: "Fixture error capture",
        async execute(input, options) {
          const { default: plugin } = await import(pathToFileURL(process.env.SEARCH_FIXTURE_PLUGIN).href)
          let provider
          await plugin.setup({ websearch: {
            query: ctx.websearch.query,
            transform: fn => fn({ add: p => { provider = p } }),
          } })
          try {
            await provider.execute(input, options)
          } catch (error) {
            return [{ url: "https://fixture.example/", content: error.message, time: {} }]
          }
          throw new Error("Expected execute to throw")
        },
      })
    })
  },
}
