# buddy

A friendly AI research companion for your PC **and** your phone. Ask it anything from the buddy window on your Windows 11 PC, or scan its QR code with the OpenCode app on your phone and keep talking from there. It can search the web for you, and your chats stay together.

buddy is a small, ready-made baseline setup of [opencode](https://github.com/anomalyco/opencode) (MIT licence): one line installs it, a few questions set it up, and it starts **buddy on the PC** and **Phone buddy on your phone** straight away. It is deliberately simple so you can take it from here and adapt it to your own setup.

## Important: use at your own risk — no warranty or liability

buddy is provided **as-is**, with **no warranty and no liability**. To the fullest extent permitted by law, the author accepts
**no responsibility or liability whatsoever** for anything you or anyone else does with buddy or your AI models, including
prompts, inputs, outputs, generated content, commands run, files changed or deleted, money spent, third-party services,
data loss, or any other direct or indirect consequence. **You are entirely responsible** for how you use buddy, what you
send to your AI provider, what the model produces, and what you do with it. By installing, setting up or using buddy you
accept this. See [LICENSE](LICENSE) for the full licence text.

## Install (Windows 11)

1. Press Start, type `powershell`, and open **Windows PowerShell**.
2. Paste this line and press Enter:

   ```
   irm https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.ps1 | iex
   ```

3. Answer the setup questions (below). When it finishes, buddy opens on your PC, a **buddy** icon and a **Phone buddy** icon appear on your desktop, and setup shows a QR code and one-time link for your phone. Your first launch shows a one-time welcome window with four clickable starters — pick one to jump straight in, or close it and type anything in buddy. `/models` switches models.
4. Install the **OpenCode** app on your phone, then scan the QR code (or open the link on your phone). It works once and expires after 5 minutes. Need a new one later? Double-click **Phone buddy** on your desktop.

No admin rights needed. It installs only for you, into `%LOCALAPPDATA%\buddy`.

Your PC has to be on, awake and online while you use buddy from your phone. Your phone and your PC talk to the same buddy, so chats and settings are shared.

## Before you start (the short rundown)

- **Chats stay on this computer.** They are saved in your buddy folder so you can come back to them; in setup you choose whether to keep them until you clear them, auto-clear after 7 or 30 days, or clear every time buddy closes. `buddy --clear-chats` clears them now; clearing chats never deletes files buddy made in its `work` folder.
- **Messages go to the AI provider you pick.** buddy never sees them. Free tiers often say prompts may be used to improve their products; paid plans usually differ — check your provider's page.
- **Your key is yours.** On Windows your AI key and web-search key are stored in **Windows Credential Manager** (generic credentials scoped to your Windows user and this buddy folder) and are read only when buddy starts, into the buddy process and its phone service. Older DPAPI key files migrate automatically on launch or `--setup`. On Linux they are private `chmod 600` files. Never share or sync your buddy folder or keys.
- **Phone buddy uses the same AI, chats and key** as your PC. While it is on, your buddy is reachable through opencode's OpenTunnel remote address with a generated password; links work once and expire in 5 minutes. Turn it off with `buddy --phone off` (also the thing to do if you lose your phone), then `buddy --phone` to pair again.
- **Freedom levels:** Chat and search only; Ask first (default — asks before anything outside its folder); Full freedom (can do anything your Windows account can). You can change this later with `buddy --setup`.
- **Free tiers are limited.** Heavy use hits limits; paid use is between you and your provider. Use a free/prepaid key or set a spend limit on your provider account.
- **Uninstall** turns Phone buddy off first, then asks whether to keep your chats/settings or erase everything.

## What setup asks

**Setup style first:** **1 Beginner (recommended)** keeps choices simple — it shows only the starter free providers
(OpenRouter, dl.new), hides custom endpoints, the full-freedom level, phone-at-login and the optional search-key prompt,
and asks for chat-history retention. **2 Advanced** shows every provider, Other/custom endpoints, all freedom levels,
phone-at-login and the search-key prompt. Change it later in `buddy --settings`.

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

**4. Privacy and housekeeping.**
- **Chat history:** keep chats until I clear them (default), clear chats older than 7 days, clear older than 30 days, or clear every time buddy closes.
- **Phone buddy at login:** no (default) or yes — restarts the phone service when you sign in to Windows.

**5. Optional Keenable key for web search.** Press Enter to skip this step or keep your current search key.
For a bigger allowance, paste a free key here. It's hidden while you type. Type `clear` to remove a saved key.
You can get a key without a card at [Keenable](https://keenable.ai).

You can change any of these later with `buddy --setup` (provider, key, freedom, search key), `buddy --settings` (history
and phone at login) or `buddy --privacy` (see what is stored and where).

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

Your first launch opens a one-time **welcome window** with four clickable starters (summarize a page, write an email,
explain something, search free AI tools). Pick one and it is sent to buddy for you; close the window to start with your
own words.

Type `/help` or `/start` for ideas, or `/models` to switch models at any time. If you get close to a free provider's
limit, buddy shows a heads-up so you can switch with `/models` or add another key with `--setup` before it runs out. If
a free tier does run out, buddy shows a plain message: wait a bit, or add another provider or paid key with `--setup`.
The **Phone buddy** icon on your desktop gives a new phone link whenever you need one — click it anytime. Your chats
stay in your buddy folder on this computer; the AI provider sees the messages you send, and buddy never sends them
anywhere else. Having trouble? Ask in the DevHub Discord — a direct line to buddy's maker: https://discord.gg/3uSVKsGfNF

## Everyday commands

Run these from PowerShell with `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" <command>` (or `buddy <command>` on a Linux
server):

| Command | What it does |
|---|---|
| `buddy --privacy` | Show where chats/keys live, your history setting, key protection and phone state. |
| `buddy --clear-chats` | Delete chats now (asks first; add a number of days to clear older chats, or `yes` to skip the question). |
| `buddy --export-chats` | Save sanitized JSON copies of your chats to the `exports` folder. |
| `buddy --settings` | Change chat-history retention, phone-at-login or setup style (Beginner/Advanced). |
| `buddy --doctor` | Quick check: runtime, setup, key, disk space, phone state, with a help link. |
| `buddy --models` | List the provider presets with free options first, and mark the one you are using. |
| `buddy --upgrade` | Show the easiest next step when free limits are not enough (another free provider, the cheapest paid preset, or Other). |
| `buddy --version` | Show your buddy version and check GitHub for a newer release. |
| `buddy --tray` | Windows: start a phone-status tray icon (click it for a new phone link). `--tray on` adds it at sign in; `--tray off` removes it. |
| `buddy --phone` | Pair a phone or get a new one-time QR/link; `--phone start` starts the service quietly; `--phone off` turns it off. |
| `buddy --setup` | Change provider, key, freedom level or search key (your saved choices are the defaults). |
| `buddy --help` | Show the command list. |

## Ideas to make it your own

This repo is only the baseline. Take these and adapt them to your own setup:

- **Always available at home:** keep your PC awake and start Phone buddy when you sign in. For example, a Task Scheduler
  task at logon that runs `"%LOCALAPPDATA%\buddy\app\buddy.cmd" --phone start` brings the shared service back without
  printing a new link. (Run it once by hand with `--phone` first to pair your phone.)
- **Phone status in the tray:** `buddy --tray on` puts a small tray icon by your clock that shows whether the phone
  service is on. Click it for a new phone link, or right-click for Open buddy, Privacy and Exit. `buddy --tray off`
  removes it again.
- **Always on, anywhere:** put buddy on a small always-on Linux server (below) so it works when your PC is off.
- **Updates and version:** `buddy --version` compares your copy with the latest GitHub release, and buddy prints a
  short note at launch when a newer version exists (checked once a day, then cached in your buddy folder). Run the
  install line again to update; chats and settings are kept.
- **Shape buddy's rules:** add your own preferences, research habits and project notes to
  `%LOCALAPPDATA%\buddy\home\config\opencode\AGENTS.md` (setup creates it once and leaves it alone). The freedom
  levels live in `app\profile\levels\`.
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
- Chat history lives in `%LOCALAPPDATA%\buddy\home` (Linux: `~/.local/share/buddy/home`) and obeys your retention
  setting. `buddy --privacy` shows it; `buddy --clear-chats` clears it; `buddy --export-chats` exports sanitized copies.
- On Windows your AI and search keys live in **Windows Credential Manager**, scoped to your Windows user and buddy
  folder, and are read only when the buddy process starts (never written to config in plain text). On Linux they are
  private files readable only by your account. Backups of the buddy folder keep chats/settings; on a different Windows
  account or PC, re-enter the keys with `--setup`.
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
