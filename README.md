# buddy

[![CI](https://github.com/ItsYaBoiEd/buddy/actions/workflows/ci.yml/badge.svg)](https://github.com/ItsYaBoiEd/buddy/actions/workflows/ci.yml)

<p><picture>
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/whole-job-phone.avif">
  <source type="image/avif" srcset="docs/loops/whole-job.avif">
  <img src="docs/loops/whole-job.png" alt="buddy reads a messy folder of nine files, skips the copy and the to-do note, and makes one page with totals by month" width="100%">
</picture></p>

**buddy is an AI agent that does the work, on your own PC and from your phone.** Give it a job in plain words. It opens
your files, writes and fixes code, runs it, looks things up on the web, and hands you the finished thing. Above, a real
run: nine messy files into one page with the right totals, in 36 seconds.

It is built on [OpenCode](https://opencode.ai), the open-source coding agent, and it talks the way you like, from a
friend of a friend to a brother from another mother:

<p><picture>
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/bro-levels-phone.avif">
  <source type="image/avif" srcset="docs/loops/bro-levels.avif">
  <img src="docs/loops/bro-levels.png" alt="buddy answers the same question at all five bro levels, from a friend of a friend to a brother from another mother" width="100%">
</picture></p>

## Install

<p><picture>
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/install-phone.avif">
  <source type="image/avif" srcset="docs/loops/install.avif">
  <img src="docs/loops/install.png" alt="One line pasted into PowerShell installs buddy and starts it" width="100%">
</picture></p>

On Windows 11, press Start, open **Windows PowerShell**, paste this and press Enter:

```
irm https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.ps1 | iex
```

Answer a few questions and buddy opens. **Start free, with no account and no key**, on OpenCode's free models. They change
over time and have a limit OpenCode doesn't publish; [the guide](docs/guide.md#the-free-start-no-account-no-key) says what
happens to what you type. Or use a key from any AI provider. No admin rights needed. On [a Mac](docs/guide.md#install-macos) or
[Linux](docs/guide.md#buddy-on-an-always-on-server) it is one line too. By installing you accept the
[no-liability notice](#use-at-your-own-risk) below.

## What it does

**Code.** A real run: it found the mistake, fixed one line, asked before running it, and proved it.

<p><picture>
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/fixes-code-phone.avif">
  <source type="image/avif" srcset="docs/loops/fixes-code.avif">
  <img src="docs/loops/fixes-code.png" alt="buddy finds the wrong line in a script, fixes it, asks before running it, then checks four bills that all come out right" width="100%">
</picture></p>

It also searches the web with links to its sources and runs jobs [on a schedule](docs/guide.md#scheduled-check-ins).

## It asks first

<p><picture>
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/asks-first-phone.avif">
  <source type="image/avif" srcset="docs/loops/asks-first.avif">
  <img src="docs/loops/asks-first.png" alt="buddy asks before it opens a web page: Allow once, Always allow or Reject" width="100%">
</picture></p>

Out of the box buddy works in its own folder and asks before it runs anything, uses the web or goes outside that folder.
You can turn that down to chat only, or up to [full freedom](docs/guide.md#what-setup-asks).

## On your phone

<p><picture>
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/same-chat-phone.avif">
  <source type="image/avif" srcset="docs/loops/same-chat.avif">
  <img src="docs/loops/same-chat.png" alt="Scan the code on your PC and the same chat carries on from your phone" width="100%">
</picture></p>

Install the **OpenCode** app, scan the code buddy shows, and carry on the same chat. Your PC has to stay on and online.
For a new code, double-click **Phone buddy** on your desktop.

## Settings in one place

<p><picture>
  <source media="(max-width: 600px)" type="image/avif" srcset="docs/loops/hub-phone.avif">
  <source type="image/avif" srcset="docs/loops/hub.avif">
  <img src="docs/loops/hub.png" alt="buddy hub worked with the arrow keys: phone, settings, save" width="100%">
</picture></p>

Open **buddy hub** on your desktop to change the model, style, phone or privacy with the arrow keys.

## Good to know

- **Your chats stay on your computer.** What you type goes to the AI provider you pick (OpenCode and the model's host on the free start); web searches go to a search service.
- **Giving buddy your files:** press Win+R, paste `%LOCALAPPDATA%\buddy\work`, and put copies there.
- **It can get things wrong.** Keep copies of files that matter and check important results.
- **Everything else** is in [the full guide](docs/guide.md): commands, providers, privacy, uninstalling and making it your own.
- **Stuck?** Ask in the [DevHub Discord](https://discord.gg/3uSVKsGfNF).

## Use at your own risk

buddy is provided **as-is**, with **no warranty and no liability**. To the fullest extent permitted by law, the author accepts
**no responsibility or liability whatsoever** for anything you or anyone else does with buddy or your AI models, including
prompts, inputs, outputs, generated content, commands run, files changed or deleted, money spent, third-party services,
data loss, or any other direct or indirect consequence. **You are entirely responsible** for how you use buddy, what you
send to your AI provider, what the model produces, and what you do with it. By installing, setting up or using buddy you
accept this. See [LICENSE](LICENSE) for the full licence text.

## Licence

MIT. buddy is built on [opencode](https://github.com/anomalyco/opencode), which is MIT too; see
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). If you find buddy useful, a star would be nice.
