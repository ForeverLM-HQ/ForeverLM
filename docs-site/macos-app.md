---
layout: doc
title: macOS App
---

# macOS App

<img src="/screenshots/macos.png" alt="ForeverLM on macOS" style="max-width: 680px; margin: 16px auto; display: block; border-radius: 8px; box-shadow: 0 2px 12px rgba(0,0,0,0.12);" />

ForeverLM is a macOS app for tracking your learning sources, planning what to review, listening to articles, and using AI tutors like Claude, ChatGPT, Gemini, Grok, Edison Scientific, or the built-in Chat panel.

You work in **notebooks**. A notebook holds the sources for one piece of work — a topic, a person's research, a paper to review — with a chat that reads the sources you tick and a Studio that makes audio overviews, reports, cards and courses from them. Every source lives once in your library and can be in any number of notebooks, and each window opens in the notebook you last worked in. See [Notebooks](/studio#notebooks).

## Requirements

- macOS 14 (Sonoma) or later
- Apple Silicon or Intel Mac

## Install

[Download the app](https://foreverlm.com/releases/ForeverLM-1.0.0-build318-universal.dmg) — a notarized universal binary that runs on both Apple Silicon and Intel Macs. It checks for updates hourly and at launch, then offers each new version in the sidebar.

Drag ForeverLM into Applications and open it. While the installer is still mounted, ForeverLM asks whether to move it to the Trash; it ejects the installer and moves the downloaded `.dmg` there. **Keep** leaves it alone, and ForeverLM does not ask about that installer again.

The first launch after an update opens a **What's New** sheet with that release's highlights from this changelog — and, if you skipped a few releases, theirs too. **ForeverLM → What's New in ForeverLM…** brings it back at any time.

New versions reach beta testers first. To be one of them, turn on **Settings → General → Updates → Get beta releases**: your Macs are then offered each beta as well as each regular release, whichever is newer, and show the features still in beta (the Canvas and the Atlas for now). The switch follows your account to all of your Macs. Turning it off hides those features again and never moves a Mac back to an older version; it stays on the beta it has until the next regular release passes it. While a Mac runs a beta, **ForeverLM → About ForeverLM** and the version under Settings say so: "Version 0.123.0 Beta (192)".

## First Launch

ForeverLM asks you to **Sign in with Apple** before anything else. Your Apple Account is your ForeverLM account: there is no separate password to create, no card is needed, and the same sign-in works on every device. Signing in starts your 7 free days of the whole app; after that, ForeverLM is $19 paid once (no subscription), in **Settings → Billing**. In the Mac app, Apple's sign-in opens in a sheet inside the app; sign in as you would on any Apple device and choose whether to share or hide your email.

The in-app Chat, quizzes and background AI work run on your own [OpenRouter API key](https://openrouter.ai/keys), billed by OpenRouter at its cost with nothing added; OpenRouter is the provider supported today. ForeverLM adds nothing to it: add the key from the OpenRouter button at the bottom of the sidebar, then pay models at cost or use free models, which cost $0. Connecting Claude, ChatGPT, Gemini, or Grok [over MCP](/setup-mcp) needs no key and nothing extra to buy.

After signing in, the **Set up ForeverLM** guide opens over the Studio. It starts with a short story of what ForeverLM is for and how it works, then asks one question to a page. After Full Disk Access (below), its AI step is two short pages: **Connect OpenRouter** (where **Have OpenAI or Anthropic API credits?** shows how to let those credits pay for their models through OpenRouter), then **Pick your models**, where one tap takes the recommended set (chat on an open-weights model run by US hosts, background work on OpenRouter's free models with a cheap backup). **Choose my own** opens the model the chat starts on and the one background work (transcripts, cleanup, metadata) runs on, a free model whose providers may keep what you send or a paid one, and, with a free model, an answer about meetings, which stay on a paid model unless you let them use the free one too, since a meeting's transcript holds private conversations. The switch **Don't show models that train on my data** is in **Settings → Data & Privacy**. Continuing lets ForeverLM use the key for that work, and **Settings → Background** changes the model later, for text-only work and for multimodal work (work that looks at a figure or a slide), a free model included, and gives any one task a model of its own on the Tasks tab; while meetings are kept off a free model, it names the model they use. The other steps bring your first sources in, one at a time: Apple Podcasts, the browsers whose Reading List ForeverLM reads, where your papers live, then the books, courses, meetings or YouTube you tick, each on a page of its own; the last asks which AI apps you pay for and walks you through adding ForeverLM to each, which costs nothing. **Skip this step** moves on where a step allows it. First setup has no close button, because it is worth finishing; once you have finished it, **ForeverLM → Set Up ForeverLM…** reopens the guide, with a × to close it. When you finish, the Reader comes forward with four things to try first: read something you saved, quiz yourself on it, ask about your library, and plan your day. A short tour of the window follows. It opens your Library and lays a map over the window: every icon on the strip at the left is named, and your Library and the sidebar of chats and notebooks are outlined. Then it lights one control at a time with a line beside it, and most steps are yours to do on the real control: open one of your sources, drag Home onto the window's right edge to chat beside what you read (an animation shows the drag), open Memory, open the Space, and fold the sidebar and bring it back. The tour moves on as you do each one; the others have **Next**, and the × ends it. **ForeverLM → Take the Tour** runs it again. **New Notebook** in the Space, on the icon strip at the left, starts your first notebook; after that, each window opens in the notebook you last worked in.

## Safari Reading List Access

ForeverLM discovers articles you save to your **Safari Reading List** by reading Safari's bookmarks file. macOS protects that file, so setup asks for access before its first source step, and a later check reports it if access is still missing: open **System Settings** → **Privacy & Security** → **Full Disk Access**, add ForeverLM with the **+** button (macOS does not list it until you do), turn it on, then relaunch the app. Setup, the guide and the empty-library screen all offer a button that takes you there, and setup comes back to the same step after the relaunch.

Without that access, you can still add sources by pasting URLs, dropping PDFs, or saving to the Chrome or Brave reading list.

## Using with AI

Select sources in the Library and [drag them into Claude, ChatGPT, Gemini, Grok, or Edison Scientific](/drag-and-drop) — no setup required.

For a persistent connection where your AI can search your full library without dragging, you can optionally [connect an AI assistant](/setup-mcp). Claude users can [add ForeverLM as a custom plugin](/setup-mcp#claude-custom-connector); it is not in the Claude Directory yet. The [official ChatGPT plugin](/setup-mcp#official-extensions) is being corrected and resubmitted after OpenAI's reviewers could not complete sign-in; custom MCP setup remains available until it is public. Grok users can [add ForeverLM as a custom plugin](/setup-mcp#grok-custom-connector) at grok.com/connectors; it is not in the Grok catalog yet. For always-on access, open Web Studio, choose **MCP** in Chat, and authorize the separate hosted connection. After **MCP ✓** appears, the Mac app and Web Studio can both stay closed.

You can also use [in-app Chat](/in-app-chat) when you want to stay inside ForeverLM. It uses your configured API provider, saves review sessions, and links completed reviews back to sources.

## Key Features

- **Notebooks**: the sources for one piece of work, with its chat and its Studio's audio overviews, reports, cards and courses
- **Library**: every source in one place, managed across the whole window (⇧⌘L)
- **Schedule**: assign sources to days and track review progress
- **In-app Chat**: ask questions and run reviews with your own API provider
- **Live meetings**: a call's transcript and slides as it happens, with a chat beside it ([below](#live-meetings))
- **Memory**: the cards you keep from your sources, drafted for you as you finish them, reviewed across every notebook or one
- **Teams**: a shared library beside your own, stored in its creator's iCloud; share sources, notebooks, Pages and chat transcripts by copy and work a task board together ([Teams](/teams))
- **Text to Speech**: listen to articles and text sources with on-device or cloud TTS
- **Source ingestion**: automatic discovery from browser reading lists, local PDFs, podcasts
- **Drag & drop to AI**: drag sources into Claude, ChatGPT, Gemini, Grok, or Edison Scientific
- **Semantic search**: find sources by concept across your entire library
- **iCloud sync**: all data stored in your private iCloud container, with sync status in Settings

## Learning Lab

Open **View → Learning Lab…** in a Mac workspace. In a notebook, choose **Learning Lab** in Studio to work with its sources. In a saved source’s Reader, open **⋯ → Learning Lab** and choose an exercise. A text selection carries into the exercise, and a PDF opens on the current page. The source picker also lets you choose another passage, figure or PDF page.

Predict a figure before revealing it, rebuild a mechanism with labeled arrows, compare two findings and revise your judgment, or apply a shared rule to a third case. In **Change a model**, alter the thermostat’s delay, run it beside the original, and compare the traces with measurements.

Your working draft resumes for that source or notebook on this Mac. **Open in Reader** returns to the cited passage or PDF page. **Save as Page** opens an editable ForeverLM Page containing your work, source links and, for visual exercises, the diagram. A notebook exercise files the Page in that notebook.

To test the branch with your library on a configured development Mac, run `ForeverLMApp/scripts/build_dev.sh --library-preview --launch`. The first build takes a local snapshot of your database and copies the library’s files. Later builds reopen the same preview, including the Pages you make there. The preview runs in DevLM and keeps its library separate from your daily app and your ordinary Dev library.

## Live Meetings

**Chat → Live Meeting**, or **Live Meeting** in the Library's Meetings, opens a pane for a call happening now: Google Meet in a browser, Zoom, Teams, any app. It is named after the meeting on your calendar; change the name if you like and press **Start**.

- **The transcript** fills in as people talk. It is made on this Mac by macOS's own speech model, so nothing is sent anywhere and nothing is billed. **Me** is your microphone and **Them** is everyone else on the call; the Mac can't tell the other people apart. Wear headphones if you can; without them, ForeverLM leaves out the call's words it hears again through your microphone.
- **Watch Slides…** asks which window (or display) to watch. Each time the slide changes, ForeverLM keeps a picture of it. The slides line up along the bottom of the pane.
- **Ask** opens the chat beside the pane with the meeting in it. Every message you send reads everything said so far and the words on each slide, so you can ask "what paper did they just mention?" while the call is still on. To have the chat look at a slide itself, ask about it ("what's on slide 4?").
- **Stop** saves the meeting. It is a meeting like any other under Meetings, in the series named after it, with its transcript and slides, and it is saved as you go, so quitting by accident keeps what was heard.

The first time, macOS asks to allow ForeverLM under **Screen & System Audio Recording** and to use the microphone, and the speech model downloads once. Live meetings need macOS 26 or later, and run only on the Mac.
