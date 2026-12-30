# buddy

A friendly AI research companion for your PC **and** your phone. Ask it anything from the buddy window on your Windows 11 PC, or scan its QR code with the OpenCode app on your phone and keep talking from there. It can search the web for you, and your chats stay together.

buddy is a small, ready-made baseline setup of [opencode](https://github.com/anomalyco/opencode) (MIT licence): one line installs it, a few questions set it up, and it starts **buddy on the PC** and **Phone buddy on your phone** straight away. It is deliberately simple so you can take it from here and adapt it to your own setup.

## Install (Windows 11)

1. Press Start, type `powershell`, and open **Windows PowerShell**.
2. Paste this line and press Enter:

   ```
   irm https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.ps1 | iex
   ```

3. Answer the setup questions (below). When it finishes, buddy opens on your PC, a **buddy** icon and a **Phone buddy** icon appear on your desktop, and setup shows a QR code and one-time link for your phone. Type anything in buddy to start, or `/models` to switch models.
4. Install the **OpenCode** app on your phone, then scan the QR code (or open the link on your phone). It works once and expires after 5 minutes. Need a new one later? Double-click **Phone buddy** on your desktop.

No admin rights needed. It installs only for you, into `%LOCALAPPDATA%\buddy`.

Your PC has to be on, awake and online while you use buddy from your phone. Your phone and your PC talk to the same buddy, so chats and settings are shared.

## What setup asks

**1. Where your AI comes from.** buddy talks to any OpenAI-compatible service. You need a key from one of them.
**New to this? Pick OpenRouter (free models) or dl.new (free DeepSeek, no card).** Both start free in under a minute:
choose the preset, open its link, create a key and paste it in.

The table shows each service's free offer (checked 30 December 2026). **These are free to start, not unlimited: heavy
use will hit their limits.** Check the provider's page before relying on one. For current free options or setup help,
join the DevHub Discord — it is a direct line to buddy's maker: https://discord.gg/3uSVKsGfNF

| Service | Free tier (as of 30 December 2026) | Get a key |
|---|---|---|
| OpenRouter | 25+ free models; 50 requests/day, 20/min (1,000/day after $10 credit); no card | https://openrouter.ai/settings/keys |
| Google AI Studio (Gemini API) | Free tier on selected models (e.g. `gemini-3.8-flash`); free-tier prompts may be used to improve Google's products | https://aistudio.google.com/apikey |
| Groq | Free plan; `openai/gpt-oss-120b` is about 10 requests/min, 100/day, 200K tokens/day | https://console.groq.com/keys |
| Requesty | Free models; 200 requests/day; no card | https://app.requesty.ai/sign-up |
| dl.new | Free 10M DeepSeek V4.1 Flash tokens/week (no card, GitHub sign-in); flat paid plans from $3/mo | https://dl.new/keys |
| Kado | Holiday invite: 25M tokens (join before 8 Jan 2027; tokens expire 1 Feb 2027 00:00 UTC); free ad-funded API, not designed for heavy coding agents | https://kado.so/invite/pfdj4wpe |
| Refuseless | Paid, cheap per use (no free tier claimed) | https://refuseless.com |

Each row is a preset in setup: pick one, open its link, create a key and paste it in. Or pick **Other** and type
any service's address, key and model name.

**2. Your key.** Paste it; it's hidden while you type and stays on your PC. Setup checks it with the provider before
finishing and says whether the key was accepted or what went wrong. **Just want to look around first?** Pick **Skip for
now** in the service menu to finish without a key, then add one later with the `--setup` command below.

**3. How much freedom buddy gets.**
- **Chat and search only**: buddy talks and searches the web, and can't touch your PC.
- **Ask first** (the default): buddy works in its own folder and asks you before running anything or changing
  anything outside it (you pick Allow once, Always allow or Reject).
- **Full freedom**: buddy can do anything you could do on this PC, without asking.

**4. Optional Keenable key for web search.** Press Enter to skip this step or keep your current search key.
For a bigger allowance, paste a free key here. It's hidden while you type. Type `clear` to remove a saved key.
You can get a key without a card at [Keenable](https://keenable.ai).

You can change any of these later: paste `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" --setup` into PowerShell.

## Phone buddy

Phone buddy is the main way in. Setup turns it on automatically and shows a QR code and link. Same AI and same chats
will appear on your phone — no second setup or key needed. The phone app and the desktop buddy connect to the same
background buddy service, so they share chats and settings.

- **New phone link:** double-click **Phone buddy** on your desktop, or run
  `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" --phone`.
- **Turn it off:** run `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" --phone off`. This stops the background service and
  removes the remote pairing. Your local buddy still works when you open it again.
- **Phone links are one-time and expire in 5 minutes.** Open a link only on your own phone.
- While Phone buddy is on, the OpenCode server is reachable from your phone through opencode's OpenTunnel remote
  address. opencode encrypts the traffic end to end and requires the server password it generates. Turn phone access
  off whenever you don't want it reachable.

## First things to try

Type anything in buddy to start. If you're not sure what to ask, try one of these:

- "Summarize this page: <paste a link>"
- "Help me write an email to my landlord about a broken boiler"
- "Search for free AI tools for students and compare the top three"
- "Explain what this folder contains and suggest a simple cleanup"

Type `/models` to switch models at any time. The **Phone buddy** icon on your desktop gives a new phone link whenever you
need one — click it anytime. Your chats stay in your buddy folder on this computer; the AI provider sees the messages
you send, and buddy never sends them anywhere else. Having trouble? Ask in the DevHub Discord — a direct line to
buddy's maker: https://discord.gg/3uSVKsGfNF

## Ideas to make it your own

This repo is only the baseline. Take these and adapt them to your own setup:

- **Always available at home:** keep your PC awake and start Phone buddy when you sign in. For example, a Task Scheduler
  task at logon that runs `"%LOCALAPPDATA%\buddy\app\buddy.cmd" --phone start` brings the shared service back without
  printing a new link. (Run it once by hand with `--phone` first to pair your phone.)
- **Always on, anywhere:** put buddy on a small always-on Linux server (below) so it works when your PC is off.
- **Shape buddy's rules:** add your own preferences, research habits and project notes to
  `%LOCALAPPDATA%\buddy\home\config\opencode\AGENTS.md` (setup creates it once and leaves it alone). The freedom
  levels live in `app\profile\levels\`.
- **Beginner mode:** hide Full freedom, custom providers and other advanced choices until someone asks for them — keep
  the default friendly and simple for first-time users.
- **Change models or providers:** rerun setup, or edit `%LOCALAPPDATA%\buddy\home\config\opencode\opencode.json` to
  add more OpenAI-compatible providers and models. Type `/models` in buddy to switch. The setup checks in `app\setup.ps1`
  show how presets are shaped.
- **Different web search:** replace or extend `app\search\server.js` and the provider setting in `app\search.json`.
- **Back up or move it:** `%LOCALAPPDATA%\buddy\home` holds your settings, keys and config; `%LOCALAPPDATA%\buddy\work`
  is buddy's own folder. Copy them to keep a buddy you like. Keep the folder private: it holds your API keys.
- **Use it from more places:** the OpenCode app on your phone, a terminal on the PC, or your own scripts talking to the
  local service. Run `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" --phone start` to bring the service up without opening
  the window.
- **Local network only:** `opencode pair` (without `--remote`) prints a pairing link for devices on your local network
  instead of opening a remote tunnel. See `opencode pair --help` from the installed runtime
  (`%LOCALAPPDATA%\buddy\runtime\opencode.exe pair --help`).
- **Fork it and strip it down or build it up:** add plugins, extra tools, a different front end, your own memory or
  workflows. The baseline is small on purpose; make it yours.

## buddy on an always-on server

You can reach buddy any time, anywhere, even when your PC is off. You need a small Linux server running Ubuntu or
Debian that you can sign in to over SSH with a key. Sign in to the server and paste this line.

```sh
curl -fsSL https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.sh | bash
```

Setup asks the same questions as on your PC. After setup, buddy shows the Phone buddy QR code and link. Scan or open it
in the OpenCode app on your phone, or run `buddy --phone` there for a fresh link. Each link works once and expires in 5
minutes. Your chats on the server are separate from your chats on the PC.

In a terminal, `buddy` opens local buddy each time you sign in over SSH. Run `buddy --autostart off` on the server to
stop that. Run `buddy --phone off` to turn phone access off. Run `buddy --uninstall` to uninstall it.

## Where your data goes

- Your chats stay in your buddy folder on this computer; they go only to the AI service you picked, under that
  service's own terms. buddy never sees them.
- Web searches go to Keenable, with Tavily's free search as backup. Keenable keeps search logs under its own terms.
  Search is free with no key needed. Each internet connection gets about 1,000 searches an hour and up to 10 a second,
  shared with everyone on that connection. Use `--setup` to add an optional free key for 100,000 searches a month
  (1,000 a month if you sign up with a disposable email address).
- While Phone buddy is on, phone pairing goes through opencode's OpenTunnel remote address (end-to-end encrypted, with
  the server password required). Turn it off with `--phone off`.
- buddy stores your keys, settings and chat history in `%LOCALAPPDATA%\buddy` on your PC (on the Linux server:
  `~/.local/share/buddy`).
- buddy never sends anything to us.

## Uninstall

Paste this into PowerShell:

```
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA%\buddy\app\uninstall.ps1"
```

Uninstall turns phone access off first and removes the buddy and Phone buddy shortcuts.
Uninstall asks whether to keep your chats, settings and the files in
buddy's folder for a later install.

## Licence

MIT. opencode is MIT too; see THIRD-PARTY-NOTICES.md.

If you find buddy useful, leave a star on GitHub — it would be nice.
