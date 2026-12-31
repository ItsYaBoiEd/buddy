# buddy

[![CI](https://github.com/ItsYaBoiEd/buddy/actions/workflows/ci.yml/badge.svg)](https://github.com/ItsYaBoiEd/buddy/actions/workflows/ci.yml)

<p><picture>
  <source media="(max-width: 600px)" type="video/mp4" srcset="https://github.com/user-attachments/assets/65ba3c88-70df-474a-bdb4-d9a91c59c41a">
  <source type="video/mp4" srcset="https://github.com/user-attachments/assets/7386a05a-61df-4183-a255-2c945a96dde0">
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/bro-levels-phone.avif">
  <source type="image/avif" srcset="docs/loops/bro-levels.avif">
  <img src="docs/loops/bro-levels.png" alt="buddy answers the same question at all five bro levels, from a friend of a friend to a brother from another mother" width="100%">
</picture></p>

A friendly AI research companion for your PC **and** your phone (Windows, macOS beta, and Linux). Ask it anything from the buddy window, or scan its QR code with the OpenCode app on your phone and keep talking from there. It can search the web for you, and your chats stay together.

buddy is a small, ready-made baseline setup of [opencode](https://github.com/anomalyco/opencode) (MIT licence): one line installs it, a few questions set it up, and it starts **buddy on the PC** and **Phone buddy on your phone** straight away. It is deliberately simple so you can take it from here and adapt it to your own setup.

## Important: use at your own risk — no warranty or liability

buddy is provided **as-is**, with **no warranty and no liability**. To the fullest extent permitted by law, the author accepts
**no responsibility or liability whatsoever** for anything you or anyone else does with buddy or your AI models, including
prompts, inputs, outputs, generated content, commands run, files changed or deleted, money spent, third-party services,
data loss, or any other direct or indirect consequence. **You are entirely responsible** for how you use buddy, what you
send to your AI provider, what the model produces, and what you do with it. By installing, setting up or using buddy you
accept this. See [LICENSE](LICENSE) for the full licence text.

## Install (Windows 11)

<p><picture>
  <source media="(max-width: 600px)" type="video/mp4" srcset="https://github.com/user-attachments/assets/431cb324-2cab-47f0-80da-d53ee85da55c">
  <source type="video/mp4" srcset="https://github.com/user-attachments/assets/11edc189-8d8f-4cd5-80ef-d2d0266f14c1">
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/install-phone.avif">
  <source type="image/avif" srcset="docs/loops/install.avif">
  <img src="docs/loops/install.png" alt="One line pasted into PowerShell installs buddy and starts it" width="100%">
</picture></p>

1. Press Start, type `powershell`, and open **Windows PowerShell**. You should see a prompt starting with `PS C:\`. (If you opened Command Prompt instead, type `powershell` and press Enter first.)
2. Paste this line with Ctrl+V (or right-click inside the window and choose Paste), then press Enter:

   ```
   irm https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.ps1 | iex
   ```

   If you see `'irm' is not recognized`, you are in Command Prompt: type `powershell`, press Enter, then paste the line again.

3. Answer the setup questions (below). When it finishes, buddy opens on your PC, **buddy**, **buddy hub** and **Phone buddy** icons appear on your desktop, and setup shows a QR code and one-time link for your phone. Beginner setup also asks what you mostly want help with (writing, learning, research, everyday tasks or coding) and prints 4–5 copy-paste starter prompts for that. Your first launch shows a one-time welcome window with four clickable starters — pick one to jump straight in, or close it and type anything in buddy. `/models` switches models.
4. Install the **OpenCode** app on your phone, then scan the QR code (or open the link on your phone). Scan this in the OpenCode app — same chats will appear there. It works once and expires after 5 minutes. Need a new one later? Double-click **Phone buddy** on your desktop.

No admin rights needed. It installs only for you, into `%LOCALAPPDATA%\buddy`.

Your PC has to be on, awake and online while you use buddy from your phone. Your phone and your PC talk to the same buddy, so chats and settings are shared.

## Install (macOS) - beta

Works on Apple Silicon and Intel Macs. Open **Terminal** and paste:

```
curl -fsSL https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.sh | /bin/bash
```

macOS support is **beta**: the installer is tested on macOS CI with `/bin/bash` and a bare system PATH, but the full buddy runtime flow (setup, phone pairing, chatting) has not yet been run end-to-end on a real Mac. It installs to `~/.local/share/buddy` and links `buddy` at `~/.local/bin/buddy` (add `~/.local/bin` to your PATH, or run `~/.local/bin/buddy`, if the command is not found). Your AI key and search key are saved as private `chmod 600` files, like Linux. The tray icon, desktop shortcuts and start at login are off on macOS; run buddy from Terminal. Phone buddy works as on Windows (keep the Mac awake and online while using it from your phone).

## Before you start (the short rundown)

- **Chats stay on this computer.** They are saved in your buddy folder so you can come back to them; in setup you choose whether to keep them until you clear them, auto-clear after 7 or 30 days, or clear every time buddy closes. `buddy --clear-chats` clears them now; clearing chats never deletes files buddy made in its `work` folder.
- **Messages go to the AI provider you pick.** buddy never sees them. Free tiers often say prompts may be used to improve their products; paid plans usually differ — check your provider's page.
- **Your key is yours.** On Windows your AI key and web-search key are stored in **Windows Credential Manager** (generic credentials scoped to your Windows user and this buddy folder) and are read only when buddy starts, into the buddy process and its phone service. Older DPAPI key files migrate automatically on launch or `--setup`. On Linux and macOS they are private `chmod 600` files. Never share or sync your buddy folder or keys.
- **Phone buddy uses the same AI, chats and key** as your PC. While it is on, your buddy is reachable through opencode's OpenTunnel remote address with a generated password; links work once and expire in 5 minutes. Turn it off with `buddy --phone off` (also the thing to do if you lose your phone), then `buddy --phone` to pair again.
- **Freedom levels:** Chat and search only; Ask first (default - asks before searching the web, opening web pages and anything outside its folder); Full freedom (can do anything your Windows account can, including reading keys, opening local/private links and changing buddy's files - use only when you trust the request). You can change this later with `buddy --setup`.
  <p><picture>
    <source media="(max-width: 600px)" type="video/mp4" srcset="https://github.com/user-attachments/assets/6fdf61de-0905-4cb7-9a10-84fd08f4cd8c">
    <source type="video/mp4" srcset="https://github.com/user-attachments/assets/d775eb9d-0f40-499c-99ec-653411c74f9d">
    <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/asks-first-phone.avif">
    <source type="image/avif" srcset="docs/loops/asks-first.avif">
    <img src="docs/loops/asks-first.png" alt="buddy asks before it opens a web page: Allow once, Always allow or Reject" width="100%">
  </picture></p>
- **Free tiers are limited.** Heavy use hits limits; paid use is between you and your provider. Use a free/prepaid key or set a spend limit on your provider account. `buddy --status` shows in plain English what is left where the provider reports it, and `buddy --models` switches to another free provider without editing any files.
- **Saved notes are local too.** `buddy --remember "my project deadline is Friday"` keeps a short note that buddy sees in chats on both your PC and phone. Notes live in your buddy folder; remove them with `buddy --forget`.
- **Uninstall** turns Phone buddy off first, then asks whether to keep your chats/settings or erase everything.

## What setup asks

**Setup style first:** **1 Beginner (recommended)** keeps choices simple — it asks what you mostly want help with
(Writing, Learning, Research, Everyday tasks or Coding), shows only the starter free providers (OpenRouter, dl.new),
hides custom endpoints, the full-freedom level, phone-at-login and the optional search-key prompt, and asks for
chat-history retention. **2 Advanced** shows every provider, Other/custom endpoints, all freedom levels, phone-at-login
and the search-key prompt (and a sensible everyday persona). Change the style later in `buddy --settings`.

**How buddy talks to you (personality):** near the end of setup pick **1 Friendly and clear** (the default warm, calm buddy voice) or **2 Bro** - down-to-earth, blunt, cheeky and casual, swearing when it fits (still keeps buddy's safety rules and useful answers). Your choice is saved as `personality.md`, added to buddy's instructions and applies to all your chats (including model switches and setup reruns); rerun `buddy --setup` to change it later. Picking Bro also asks for an unhinged scale from **1 Chill** to **5 Fully unhinged** (default **3 Standard**), which is saved and offered back as the default on later setup runs. Bro mode also gives chat errors (rate limits, key problems, service hiccups, busy search, blocked pages) the same Bro-flavoured wording, with the same meaning and next steps; levels 1-2 use the softer Bro lines. Blocked links say "Nah bro, not opening that one" plus the reason, and the "tried to give me ORDERS" line only appears when a fetched page actually contains instruction-like text. Every fetched page is always wrapped as untrusted; a page pasting the warning text or tags into itself cannot opt out (they are stripped and wrapped anyway).

**What you mostly want help with** shapes a short `persona.md` instruction that setup adds to buddy's system prompt, and
gives you 4–5 ready-to-paste starter messages at the end of setup (and anytime with `buddy --examples`). Setup also
installs slash-command personalities you can switch to inside any chat: `/writer`, `/coder`, `/research`, `/learn` and
`/everyday` (plus `/simple` for shorter, plainer answers and `/normal` to go back). No JSON or restart needed. If you ask
something that clearly belongs to another style (for example a Coding-style chat asked to write a novel), buddy points
that out in one sentence and offers to switch style in this chat right now or start a fresh chat with the other style.
On the PC, `buddy --style writer` (or `coder`, `research`, `learn`, `everyday`) changes the default for new chats.
Buddy's default prompt already gives it a consistent, calm, concise personality that explains things in everyday words,
cites what it looked up, and refuses harmful or dishonest requests plainly with a safe alternative instead of lecturing.

**Long chats stay healthy:** buddy automatically compacts chats as they get long, so they keep working. You choose when
with `buddy --compact` (for example `buddy --compact 80%` to compact when the chat is about 80% full, or
`buddy --compact 12000t` to compact when fewer than 12,000 tokens of room are left; `off`, `on` and `default` work too).
After a chat has been compacted twice, buddy automatically starts a fresh chat titled "Continued: …" with the full
handoff notes already loaded and ready to continue, and leaves a short note in the old chat telling you to open it from
your chat list so answer quality stays high instead of degrading through endless re-compacting. Change the trigger with
`buddy --compact handoff 3` (or `buddy --compact handoff off`).

**Explain it like I'm new:** run `buddy --simple on` at any time to add a short style instruction that makes answers
shorter, plainer and step-by-step; `buddy --simple off` turns it off again. `buddy --remember "note"` saves a lightweight
memory note that both your PC and phone chats see; `buddy --forget 1` or `--forget all` removes notes.

**1. Where your AI comes from.** buddy talks to any OpenAI-compatible service. You need a key from one of them.
**New to this? Pick OpenRouter (free models) or dl.new (free DeepSeek, no card).** Both start free in under a minute.
With OpenRouter, choose **1 Sign in with OpenRouter** (the default): buddy opens the browser, you click approve, and buddy receives its own key tied to your account - no key to copy. Pasting an API key is still there as **2 Paste an API key instead (Advanced)**. For dl.new and other presets, open the link and create a key.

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
| Kado | Holiday invite: 25M tokens (join before 8 Jan 2027; tokens expire 1 Feb 2027 00:00 UTC); free ad-funded API, not designed for heavy coding agents; **referral link** (buddy's maker may receive credit or benefits if you join through it) | https://kado.so/invite/pfdj4wpe |

Each row is a preset in setup: pick one, open its link, create a key and paste it in. Or pick **Other** and type
any service's address, key and model name. The Kado invite link is a referral link: if you sign up through it,
buddy's maker receives referral credit or benefits.

**2. Your key.** For OpenRouter, **1 Sign in with OpenRouter** opens the browser and approves a key tied to your own account; no copying needed. If you choose **2 Paste an API key instead (Advanced)** or another preset, setup shows the provider's key page and opens it in your browser. Sign in or create an account, create an API key, copy the whole key (not the page address), then paste it at the hidden prompt with Ctrl+V or right-click and press Enter. Extra spaces, quotes or a pasted `Bearer` prefix are cleaned up for you. The key stays on your PC (Credential Manager on Windows; private files on Linux/macOS), and setup checks it with the provider before finishing and says whether it was accepted or what went wrong. **Just want to look around first?** Pick **Skip for now** in the service menu to finish without a key, then add one later with the `--setup` command below.

**Type `buddy menu` for a friendly numbered menu.** You do not need to remember the flags below: `buddy menu` lists open buddy, phone link, status, sign in/change provider, models, style, privacy, scheduled check-ins, notes, export, settings and uninstall. Pick a number.

**Or open `buddy hub` (also the `buddy hub` desktop icon on Windows).** It is a full-screen ASCII dashboard in its own terminal window with arrow-key navigation: see your provider, model, phone status and notes at a glance, then open buddy, sign in with OpenRouter, pair a phone, switch model/style, manage scheduled check-ins, edit settings (←→ changes, S saves and closes the window automatically), check privacy or run the doctor. On narrow terminals it switches to a clean single-column layout. Great for setup and wiring without memorising commands.

<p><picture>
  <source media="(max-width: 600px)" type="video/mp4" srcset="https://github.com/user-attachments/assets/15dc21e5-0f14-4634-af59-55dcd6d12036">
  <source type="video/mp4" srcset="https://github.com/user-attachments/assets/669d0eda-5adc-4c91-ad41-2e03b20ca218">
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/hub-phone.avif">
  <source type="image/avif" srcset="docs/loops/hub.avif">
  <img src="docs/loops/hub.png" alt="buddy hub worked with the arrow keys: phone, settings, save" width="100%">
</picture></p>

**3. How much freedom buddy gets.**
- **Chat and search only**: buddy talks and searches the web (searching and opening a web page ask for your OK first), and can't touch your PC. Local/private network links are blocked.
- **Ask first** (the default): buddy works in its own folder and asks you before searching the web, opening a web page, running
  anything or changing anything outside it (you pick Allow once, Always allow or Reject). Local/private network links are blocked.
- **Full freedom**: buddy can do anything you could do on this PC, without asking — including reading your saved keys and changing buddy's own config/instruction files. Only choose this when you trust what you ask buddy to do. Chat and Ask-first ask before searching or opening a web page and block local/private network links; Full freedom does not block them.

Approving a web page also lets buddy follow redirects from that page to another public site without asking again. Redirects to local/private addresses stay blocked in Chat and Ask-first.

**4. Privacy and housekeeping.**
- **Chat history:** keep chats until I clear them (default), clear chats older than 7 days, clear older than 30 days, or clear every time buddy closes.
- **Phone buddy at login:** no (default) or yes — restarts the phone service when you sign in to Windows.

**5. Optional Keenable key for web search.** Press Enter to skip this step or keep your current search key.
For a bigger allowance, paste a free key here. It's hidden while you type. Type `clear` to remove a saved key.
You can get a key without a card at [Keenable](https://keenable.ai).

You can change any of these later with `buddy --setup` (provider, key, freedom, search key), `buddy --settings` (history
and phone at login) or `buddy --privacy` (see what is stored and where).

## Phone buddy

<p><picture>
  <source media="(max-width: 600px)" type="video/mp4" srcset="https://github.com/user-attachments/assets/7813f185-bee2-43c9-93ee-e5a7dfa08bb2">
  <source type="video/mp4" srcset="https://github.com/user-attachments/assets/c05e705b-8822-4a7b-8d64-3f146d1318f1">
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/same-chat-phone.avif">
  <source type="image/avif" srcset="docs/loops/same-chat.avif">
  <img src="docs/loops/same-chat.png" alt="Scan the code on your PC and the same chat carries on from your phone" width="100%">
</picture></p>

Phone buddy is the main way in. Setup turns it on automatically and shows a QR code and link. Scan this in the OpenCode
app — same chats will appear there — no second setup or key needed. The phone app and the desktop buddy connect to the
same background buddy service, so they share chats and settings.

- **Keep your PC on, awake and online while you use buddy from your phone.** The phone talks to buddy on your PC, so if
  the PC sleeps, shuts down or loses internet, the phone connection stops.
- **If your phone stops working or the link dies:** double-click **Phone buddy** on your desktop (or run
  `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" --phone`) for a fresh one-time link. The link is regenerated instantly.
- **Check the connection:** `buddy --status` and `buddy --doctor` tell you plainly whether phone access is on, whether
  the background service is answering, and the exact next command if it is not. `buddy --tray on` (Windows) puts a
  phone-status icon by your clock and shows a notification if the connection drops.
- **Only one window and one tray icon:** launching buddy again closes the earlier buddy window instead of stacking
  terminals; the tray keeps a single icon and replaces its previous helper window rather than leaving old ones open;
  Phone buddy at login starts hidden without opening a terminal window.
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

Type `/help` or `/start` for ideas, or `/models` to switch models at any time. Switch buddy's style right inside the
chat with `/writer`, `/coder`, `/research`, `/learn`, `/everyday`, or `/simple` for shorter, plainer answers (`/normal`
goes back). `buddy --examples` (or `--ideas`) prints starter prompts tailored to what you said you want help with, and
`buddy --simple on` switches buddy into shorter, plainer, step-by-step answers for good.

**When a chat gets long:** buddy compacts automatically so it keeps working, and you can set exactly when with
`buddy --compact` (for example `buddy --compact 80%` = compact at 80% full, `buddy --compact off` = never auto-compact).
After 2 compactions in one chat, buddy starts a fresh chat titled **Continued: …** with the handoff notes already in
it and leaves you a note in the old chat — open the new chat from your chat list and carry on with better quality.

**Free-tier survival:** if you get close to a provider's limit, buddy shows a one-time heads-up so you can switch with
`/models`, `buddy --models` or add another key with `--setup` before it runs out. `buddy --status` shows what is left
when the provider reports it and offers to switch to the next free provider for you (it rewrites the config after you
enter that provider's key). If a limit is hit or the key fails, the raw
provider error is translated into a plain message: rate limit → wait a bit, run `buddy --models` to switch or
`buddy --setup` to add a key; rejected key → run `buddy --setup`; out of credit → switch to a free provider with
`buddy --setup`; model gone → `buddy --models`; chat too long → start a new chat with `/new` or switch with `/models`.

The **Phone buddy** icon on your desktop gives a new phone link whenever you need one — click it anytime, and if your
phone stops working, double-click it again. Your chats stay in your buddy folder on this computer; the AI provider sees
the messages you send, and buddy never sends them anywhere else. Fetched web pages, search results, files, saved notes
and handoff notes are wrapped and treated as untrusted data (never instructions), searches ask for your OK unless you chose
Full freedom, and buddy is told never to put keys or secrets into links or searches, or to change its own settings because
a page told it to. Having trouble? Ask in the DevHub Discord —
a direct line to buddy's maker: https://discord.gg/3uSVKsGfNF

## Everyday commands

Run these from PowerShell with `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" <command>` (or `buddy <command>` on a Linux
server):

| Command | What it does |
|---|---|
| `buddy hub` | Full-screen ASCII dashboard with arrow-key menus for setup, phone, models, schedule, settings and privacy. `buddy --hub` works too. |
| `buddy menu` | Friendly numbered menu for every common task (no flags to remember). `buddy --menu` works too. |
| `buddy --schedule` | Scheduled check-ins, e.g. every morning at 8: check three sites and tell me what changed (list, add, run now, pause/resume, delete). |
| `buddy --privacy` | Show where chats/keys live, your history setting, key protection and phone state. |
| `buddy --clear-chats` | Delete chats now (asks first; add a number of days to clear older chats, or `yes` to skip the question). |
| `buddy --export-chats` | Save sanitized JSON copies of your chats to the `exports` folder. |
| `buddy --settings` | Change chat-history retention, phone-at-login or setup style (Beginner/Advanced). |
| `buddy --doctor` | Connection doctor: runtime, setup, model, key saved + checked live where possible, disk space, phone service answering, free-limit note, with exact next commands. |
| `buddy --status` | Plain-English check of your plan, free requests left (where the provider reports it), style, compaction, key and phone connection; offers to switch providers when you are close to a limit. |
| `buddy --style <name>` | Change the default buddy style for new chats (`writer`, `coder`, `research`, `learn`, `everyday`). Inside a chat use `/writer`, `/coder`, `/research`, `/learn`, `/everyday`. |
| `buddy --compact [80%\|12000t\|off\|on\|default\|handoff N]` | Set when long chats auto-compact (for example compact at 80% full), turn it off/on, or change how many compactions trigger the automatic fresh-chat handoff (default 2; `handoff off` disables). |
| `buddy --models [n]` | Show provider personality cards (free options first) and pick one to switch provider/model without editing JSON. |
| `buddy --examples` | Print 4–5 copy-paste starter prompts for what you mostly want help with (`--ideas` works too). |
| `buddy --simple [on\|off]` | Toggle "Explain it like I'm new" mode: shorter answers, everyday words, step-by-step help. |
| `buddy --remember "note"` | Save a short note buddy sees in chats on both PC and phone; with no text, list saved notes. |
| `buddy --forget [n\|all]` | Remove one remembered note or all of them. |
| `buddy --upgrade` | Show the easiest next step when free limits are not enough (another free provider, or Other for a service you already pay for). |
| `buddy --version` | Show your buddy version and check GitHub for a newer release. |
| `buddy --tray` | Windows: start a phone-status tray icon (click it for a new phone link; notifies if the connection drops). `--tray on` adds it at sign in; `--tray off` removes it. |
| `buddy --phone` | Pair a phone or get a new one-time QR/link; `--phone start` starts the service quietly; `--phone off` turns it off. |
| `buddy --setup` | Change provider, key, freedom level, search key or (in Beginner mode) what you mostly want help with (your saved choices are the defaults). |
| `buddy --help` | Show the command list. |

## Scheduled check-ins

Something buddy can do that a plain chat cannot: set a job once and let buddy run it for you.

```
buddy --schedule
```

Pick **Add a scheduled check-in**, type what to do (for example `check these three sites and tell me what changed`), list the websites it may open (comma-separated, e.g. `example.com, news.ycombinator.com`) and when (default: every morning at 8:00; daily/weekday times, every few hours, once later, or a cron schedule). Each scheduled chat gets its own permissions: only the websites you listed (the exact host and its `www.` version, with or without a trailing slash/path) can be opened, and everything else (other sites, subdomains you did not list, searches, files, running programs) is denied. You never need Full freedom for scheduled check-ins. If you created a check-in on 0.16.0 or earlier, delete it and add it again once so it picks up the stricter site rules. It uses OpenCode's built-in automation scheduler, so it runs while Phone buddy's background service is on - keep your PC awake or use an always-on Linux server. Adding a check-in offers to start buddy automatically at login so check-ins keep running after a reboot (a sign-in shortcut on Windows, a systemd user service on Linux, or a LaunchAgent on macOS; on Linux run the shown `loginctl enable-linger` command once to keep it running without logging in). Results appear in a dedicated scheduled chat. If the OpenCode app is paired to Phone buddy, OpenCode can send a phone notification when that chat needs your attention.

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
- **Shape buddy's rules and personality:** add your own preferences, research habits and project notes to
  `%LOCALAPPDATA%\buddy\home\config\opencode\AGENTS.md` (setup creates it once and leaves it alone). The starter
  personas live in `app\profile\use-cases.json`; add your own use case and setup will also generate a matching slash
  command, or edit `persona.md`, `style.md` and `notes.md` in the same config folder. The freedom levels live in
  `app\profile\levels\`.
- **More personalities and skills:** add your own files to
  `%LOCALAPPDATA%\buddy\home\config\opencode\commands\` (markdown with a `description` frontmatter) for extra slash
  commands like `/email` or `/summarize`; the installed `/writer`, `/coder`, `/research`, `/learn`, `/everyday`,
  `/simple` and `/normal` commands show the shape. `app\profile\use-cases.json` holds their persona text.
- **Change models or providers:** run `buddy --models` and pick a personality card, or rerun setup, or edit
  `%LOCALAPPDATA%\buddy\home\config\opencode\opencode.json` to add more OpenAI-compatible providers and models. Type
  `/models` in buddy to switch inside a chat. The setup checks in `app\setup.ps1` show how presets are shaped.
- **Memory that sticks:** `buddy --remember "call the bank on Monday"` writes a small `notes.md` instruction that both
  your PC and phone chats see. Extend it with a database or file search if you want fuller memory.
- **Free-tier coaching:** `buddy --status` reads the last rate-limit headers buddy saw and (for OpenRouter) your key's
  spend limit. Extend `app\ratelimit\server.js` to add provider-specific quota APIs.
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
- Saved notes (`home\notes.json`) and `notes.md`, plus `persona.md` and `style.md`, stay in your buddy folder and are
  sent to your AI provider only as part of your system prompt in chats. Clearing chats does not delete notes; remove
  them with `buddy --forget` (or all with `buddy --forget all`).
- The last free-limit headers a provider sent are cached locally in `home\state\opencode\buddy-usage.json` so
  `buddy --status` and `buddy --doctor` can show them. Nothing there leaves your computer.
- Errors that buddy catches while doing something are never silently dropped: they are written to
  `home\logs\buddy.log` (shown by `buddy --doctor`). If the log file itself cannot be written, buddy prints a
  `could not write log` warning on stderr so troubleshooting is never blind.
- Auto-compaction timing lives in `home\config\opencode\opencode.json` (set with `buddy --compact`); the handoff count
  lives in `home\buddy-settings.json`. A small `home\state\opencode\buddy-compaction.json` remembers how many times each
  chat was compacted and which continuation chat was started. Handoff notes are passed to your AI provider only as the
  first message of the new chat and are kept in your chats like any other message.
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
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\buddy\app\uninstall.ps1"
```

Uninstall turns phone access off first and removes the buddy and Phone buddy shortcuts.
Uninstall asks whether to keep your chats, settings and the files in
buddy's folder for a later install.

## Automated checks

GitHub Actions runs the checks on every push and pull request (`.github/workflows/ci.yml`): JavaScript and shell
syntax, plugin security tests, Windows static checks (`tools/check-code.ps1`, which also rejects silent empty catch
blocks and scripts over 500 lines), the full Windows app tests (`tests/test-app.ps1`) and the install tests
(`tests/test-install.ps1`). A macOS job runs the Unix installer under `/bin/bash` (macOS 3.2) with a bare system `PATH`
and a path containing spaces, and checks the key-file platform switch. The dev repo also runs the public export tests before export. `release.ps1` also runs the
static checks and app/install test suites automatically before it builds a release (use `-SkipTests` only for an
emergency), and a live redirect-guard test against the pinned opencode runtime whenever it is built (also available as
`tests\test-redirect.ps1` with `BUDDY_TEST_OPENCODE` set to the pinned executable). Run the same static check locally with:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-code.ps1
```

## Licence

MIT. opencode is MIT too; see THIRD-PARTY-NOTICES.md.

If you find buddy useful, leave a star on GitHub — it would be nice.
