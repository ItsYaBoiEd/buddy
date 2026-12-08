# buddy

A friendly AI research companion that lives in a window on your Windows 11 PC. Ask it anything; it can search the web
for you, and it remembers your chat when you come back.

buddy is a ready-made setup of [opencode](https://github.com/anomalyco/opencode) (MIT licence): one line installs it,
a few questions set it up, and an icon on your desktop opens it.

## Install (Windows 11)

1. Press Start, type `powershell`, and open **Windows PowerShell**.
2. Paste this line and press Enter:

   ```
   irm https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.ps1 | iex
   ```

3. Answer the setup questions (below). buddy opens when you're done, and a **buddy** icon appears on your desktop.

No admin rights needed. It installs only for you, into `%LOCALAPPDATA%\buddy`.

## What setup asks

**1. Where your AI comes from.** buddy talks to any OpenAI-compatible service. You need a key from one of them. Some
places to get one (the models shown are only examples; which one you pick, and what it costs, is up to you):

| Service | Cost | Get a key |
|---|---|---|
| OpenRouter | Some free models, no card | https://openrouter.ai/settings/keys |
| packet.ai | Free until 16 December 2026, then pay per use | https://dash.packet.ai |
| Refuseless | Cheap, pay per use | https://refuseless.com |

Or pick **Other** and type any service's address, key and model name.

Free options come and go quickly. For what's free right now, join the DevHub Discord: https://discord.gg/3uSVKsGfNF

**2. Your key.** Paste it; it's hidden while you type and stays on your PC.

**3. How much freedom buddy gets.**
- **Chat and search only**: buddy talks and searches the web, and can't touch your PC.
- **Ask first** (the default): buddy works in its own folder and asks you before running anything or changing
  anything outside it (you pick Allow once, Always allow or Reject).
- **Full freedom**: buddy can do anything you could do on this PC, without asking.

**4. Optional Keenable key for web search.** Press Enter to skip this step or keep your current search key.
For a bigger allowance, paste a free key here. It's hidden while you type. Type `clear` to remove a saved key.
You can get a key without a card at [Keenable](https://keenable.ai).

You can change any of these later: paste `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" --setup` into PowerShell.

## Use buddy from your phone

The free Termius app opens the same buddy, with your chats and settings, on your home Wi-Fi.
Your PC must be on and awake, and your phone must be on the same Wi-Fi. For access any time, anywhere,
buddy needs a machine that stays on.

1. On the PC, run `& "$env:LOCALAPPDATA\buddy\app\buddy.cmd" --phone` in PowerShell. Choose **2 yes**
   and confirm you're on your home Wi-Fi.
2. In Termius on the phone, open **Keychain**, tap **+**, choose **Generate Key**, name it and save it.
   Open the key and copy its **public key**. Send that line to your PC, paste it into setup and allow the Windows prompt.
   The phone signs in with its key only. There is no password to leak.
3. In Termius, add a host. Enter the address setup shows, port `22`, username `buddyphone`, and select
   the key you just made. Tap the host to open buddy.

Run the same PowerShell command to use a new phone key (option **2**) or turn access off (option **3**).

Away from home: Tailscale (free) can connect your phone to your PC from anywhere while the PC is on; buddy doesn't set it up for you.

## buddy on an always-on server

You can reach buddy any time, anywhere, even when your PC is off. You need a small Linux server running Ubuntu or
Debian that you can sign in to over SSH with a key. Sign in to the server and paste this line.

```sh
curl -fsSL https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.sh | bash
```

Setup asks the same questions as on your PC. After setup, buddy opens each time you sign in over SSH. In Termius on
your phone, add the server's address, your user name and your key, then tap the server. On your PC, use SSH from a
terminal. Your chats on the server are separate from your chats on the PC.

Run `buddy --autostart off` on the server to stop buddy opening at sign-in. Run `buddy --uninstall` to uninstall it.

## Where your data goes

- Your chats go to the AI service you picked, under that service's own terms.
- Web searches go to Keenable, with Tavily's free search as backup. Keenable keeps search logs under its own terms.
  Search is free with no key needed. Each internet connection gets about 1,000 searches an hour and up to 10 a second,
  shared with everyone on that connection. Use `--setup` to add an optional free key for 100,000 searches a month
  (1,000 a month if you sign up with a disposable email address).
- buddy stores your keys, settings and chat history in `%LOCALAPPDATA%\buddy` on your PC.
- buddy never sends anything to us.

## Uninstall

Paste this into PowerShell:

```
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\buddy\app\uninstall.ps1"
```

If phone access is on, uninstall turns it off first. Allow the Windows prompt to continue.
Uninstall asks whether to keep your chats, settings and the files in
buddy's folder for a later install.

## Licence

MIT. opencode is MIT too; see THIRD-PARTY-NOTICES.md.
