---
layout: doc
title: Connect an AI Assistant
---

# Connect an AI Assistant

Connecting an assistant is part of ForeverLM, with nothing extra to buy: it works in your 7 free days and after you pay ($19 once, no subscription, in **Settings → Billing**), for Claude, ChatGPT, Grok, Gemini, Claude Code, Antigravity and every other MCP client on your account. Once the 7 free days are over and nothing is paid, assistants are told "Your free days of ForeverLM are over. Open ForeverLM on your Mac to continue."

::: tip Most people don't need this
The easiest way to use your sources with AI is to [drag & drop](/drag-and-drop) them directly from Studio. A persistent connection lets an assistant search your full library and run review sessions without dragging files each time.
:::

ForeverLM can host the connection from your private iCloud library, so the Mac app and Web Studio can both stay closed. Open Web Studio once, choose **MCP** in Chat, and complete the separate iCloud authorization for always-on access. You can also do it on a phone, at [always-on MCP setup](https://app.foreverlm.com/mcp-connect.html).

With always-on access, an assistant can also change your library while your Mac sleeps: add, edit, move and delete sources, highlights, ideas, notebooks, Goals, Board cards, pages, chats, study cards, courses, Canvases and sites, and plan your Schedule. [Hosted and active-Mac execution](/mcp-tools#hosted-and-active-mac-execution) lists what still needs a Mac.

Without always-on access, assistants reach your library through ForeverLM on your Mac, which keeps running in the menu bar when you close its windows or press ⌘Q. Quit it for good from the ∞ icon in the menu bar, or with ⌥⌘Q. To have ⌘Q quit as usual, turn off **Keep ForeverLM in the menu bar** in **Settings → MCP**.

::: warning Hosted MCP privacy
Always-on MCP keeps a revocable iCloud session and an account-scoped cache of synced library metadata, notebooks, Schedule relationships, and saved reviews in ForeverLM-operated Cloudflare storage. Source files remain in iCloud and readable source text is fetched only when a tool requests it. MCP traffic is not end-to-end encrypted from ForeverLM infrastructure.
:::

## Official extensions

- **Claude:** ForeverLM works today as a [custom Claude connector](#claude-custom-connector) on web, desktop, and mobile, and as a [Claude Code plugin](#claude-code-plugin) from its public marketplace. It is **not** in the [Claude Directory](https://claude.ai/directory) or the Claude plugin directory yet; both submissions are in progress. Use the setups below until the listings exist.
- **ChatGPT and Codex** share one [Plugins Directory](https://chatgpt.com/plugins). ForeverLM is awaiting approval and publication. Use the custom setup below for now.
- **Grok:** ForeverLM works today as a [custom Grok connector](#grok-custom-connector) on web, iOS, and Android. It is **not** listed in the [Grok connector catalog](https://grok.com/connectors) yet. Use the custom setup below until a catalog tile exists.
- **Antigravity:** ForeverLM is packaged as an official Antigravity plugin bundling the remote Streamable HTTP MCP server, eight study skills, and agent rules. It is submitted to the [Antigravity Marketplace](https://antigravity.google/docs/plugins/marketplace) (`antigravity-plugins-partners/plugin/foreverlm`). Use the setup below to install the plugin or connect directly.

Until the ChatGPT plugin is public, use the custom setup below. ForeverLM will replace that primary action with OpenAI's canonical listing link after publication; no draft or guessed link is used.

Until ForeverLM appears in the Grok catalog, use the custom Grok connector below. ForeverLM will replace that primary action with the live grok.com/connectors listing after xAI publishes it; no draft or guessed catalog URL is used.

## Claude custom connector

ForeverLM is not in the Claude Directory. Add it as a custom connector instead:

1. In Web Studio, choose **MCP** in Chat and authorize always-on iCloud access. **MCP ✓** confirms it is ready.
2. In Claude on the web, open **Customize → Connectors** (Settings → Connectors redirects there).
3. Choose **Add custom connector**, name it **ForeverLM**, and enter this MCP URL: `https://plugin.foreverlm.com/mcp`. Choose **Continue**.
4. Under **Authentication**, choose **Sign in now**. If Claude marks another option **Detected**, change it anyway: the gateway answers MCP discovery before sign-in, but every data-bearing tool needs your account.
5. Under **OAuth client**, choose **Register automatically**. ForeverLM registers Claude through Dynamic Client Registration; it does not read Claude's published identity, so **Use Claude's published identity** does not connect.
6. Choose **Add**, open the new **ForeverLM** entry, choose **Connect**, and complete Sign in with Apple.
7. Ask Claude to check the ForeverLM connection.

Once added on claude.ai, the plugin is also available in Claude Desktop and on Claude mobile under the same account. On a Team or Enterprise plan the entry is shared with the whole organization, so removing it removes it for everyone.

::: info Why the icon can lag behind the brand
Claude draws a custom plugin's icon from Google's favicon cache for the site's root domain (`foreverlm.com`), not from the MCP host. That cache refreshes on Google's schedule, so a recently changed mark can keep showing its predecessor for a while after the site itself is up to date. A directory listing would carry the name and icon directly, which is why one is worth having.
:::

## Claude Code plugin

Claude Code and Cowork can install ForeverLM as a plugin today from its public marketplace, ahead of the directory listing:

```bash
claude plugin marketplace add ForeverLM-HQ/foreverlm-plugins
claude plugin install foreverlm@foreverlm
```

Then run `/mcp` in Claude Code, choose **foreverlm**, and complete Sign in with Apple. The plugin bundles the remote MCP server and eight skills: a paper-library migration that moves a [Zotero, Paperpile or Mendeley library](/papers#coming-from-a-reference-manager) into ForeverLM once; a chat export that brings a conversation held with another assistant into ForeverLM as a chat, with the Markdown it produced saved as Pages and its citations linked to your Sources (not from Claude, where ForeverLM does not offer the import); an AI cost review that reads your AI usage ledger, names the tasks and models behind the spend, and proposes cheaper model settings from the [MCP tools](/mcp-tools#settings) that it applies only once you approve them; a walkthrough writer that explains a paper, book chapter or article the way a good textbook does, one point at a time with short questions after the points they test, and saves it as the source's walkthrough; an explainer builder that designs a page of prose and working figures with you and saves it as a site; a figure coverage check that goes through your papers, finds the ones whose text refers to Extended Data or supplementary figures their PDF does not carry, and offers to replace a copy with the journal's full article PDF once you approve; the day's concept cards, one idea as one picture for each new source, whose links open the sources in your library; and Prof's morning, which runs ForeverLM's learning assistant in Claude on your own plan. Once ForeverLM is published in the Claude plugin directory, `/plugin` will offer it without adding the marketplace.

## ChatGPT custom setup

1. In Web Studio, choose **MCP** in Chat and authorize always-on iCloud access. **MCP ✓** confirms it is ready.
2. Open [ChatGPT Plugins](https://chatgpt.com/plugins) and search for **ForeverLM**. Use the existing plugin for your library, concept cards and reviews.
3. Only if ForeverLM is missing, choose **+ → Add custom MCP server**. Name it **ForeverLM**, enter `https://plugin.foreverlm.com/mcp`, choose **OAuth** and review the permissions before creating it.
4. Choose **Connect** and sign in with the same Apple Account you use for ForeverLM.
5. In a new chat, select **ForeverLM** and ask it to list your notebooks. Keep ForeverLM open and connected on your Mac for tools that need the desktop app.

If tools are missing, reconnect the existing plugin and ask your workspace admin to refresh its tools. Availability depends on your [ChatGPT plan and workspace permissions](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt).

### Open ForeverLM in Codex

Choose **ForeverLM** in the sidebar. Home opens while **Today**, **Notebooks** and **Recently added** load. You can switch tabs right away. If a section can’t load, it shows the reason and the other sections stay available.

### Visual explainers inside Codex

Open **ForeverLM** in the Codex sidebar, then **Visual explainers**. Keep ForeverLM open and connected on your Mac. Search by title, description or source, or choose **Start** to go through the full collection. The arrows beside the count move between explainers. Buttons inside a visual change that scene.

Choose **Guide me** to discuss the open visual in chat. In a voice session that can call tools in the panel, try “Show my first visual explainer”, “What changed here?”, “Press Next in this diagram” or “Go to the next explainer”. The assistant can read visible labels and operate the controls the visual exposes. A drawing with no text may need the saved description or source. Voice runs in the host app.

The panel plays saved HTML, scripts, pictures and media in isolation. External resources remain blocked. If your Mac cannot send a large file, choose **Open in ForeverLM**. Browsing does not start a review, change a grade or generate anything.

### Change a concept card by pointing and talking

Open a concept card in ForeverLM on your Mac, rest the pointer on the piece you mean, and tell your assistant what to change: "make this arrow thicker", "this label is wrong, it should say triplet", "explain this part". It works in any assistant connected to ForeverLM, typed or spoken; with a voice assistant you only point and talk.

The assistant asks ForeverLM what you have open and what the pointer rests on. ForeverLM outlines that piece for a moment, so you can see what "this" was taken to mean. Selected words count too. The assistant then changes just that piece, and the card redraws where you left it: the same tab, the same toggles and scrubber position, the same scroll, with the changed piece outlined briefly.

Every change keeps the card as it was. Say "undo that", or click **Undo** in the notice ForeverLM shows after a change, and the card goes back; undoing an undo puts the change back. ForeverLM keeps the last 30 versions of a card on the Mac that made the changes.

The chat inside ForeverLM knows the same thing: with a card open beside it, "this piece" means what your pointer last rested on.

On the iPhone, type what should change in the line under an open card, or tap its microphone and say it. To point at a part, tap the lasso and **Circle What to Change** first. The card is redrawn in place on your chat model while you carry on, and **Undo** in the note that follows puts it back as it was.

## Grok custom connector

1. In Web Studio, choose **MCP** in Chat and authorize always-on iCloud access. **MCP ✓** confirms it is ready.
2. Open [grok.com/connectors](https://grok.com/connectors).
3. Choose **New Connector**, then **Custom**.
4. Name the plugin **ForeverLM** and enter this MCP URL: `https://plugin.foreverlm.com/mcp`.
5. Complete Sign in with Apple.
6. In a Grok conversation, enable ForeverLM from Plugins and ask Grok to check the connection.

The same plugin is then available in Grok on web, iOS, and Android. If **Custom** is missing, the Grok plan may not include custom MCP plugins. On Grok Business and Enterprise, a team administrator must first add the custom MCP server in the [xAI console](https://console.x.ai).

::: info Catalog listing vs. custom plugin
The Grok catalog does not yet include a ForeverLM tile. A plugin you add yourself is named **ForeverLM** and shows as custom. Keep using that until a catalog listing exists. Do not look for a ForeverLM catalog URL; none has been published.
:::

### Grok Build (CLI)

Grok Build is a separate terminal surface. Adding the server there does not publish ForeverLM in the grok.com catalog.

```bash
grok mcp add --transport http foreverlm "https://plugin.foreverlm.com/mcp"
```

Complete Sign in with Apple on first use, then ask Grok to call `get_mcp_status`.

## Kilo

On a Mac where ForeverLM is signed in, Kilo does not need its own Sign in with Apple. ForeverLM grants Kilo and stores the credential Kilo already looks for. Install both, and the ForeverLM tools are there the next time ForeverLM is open.

A Kilo config that does not mention ForeverLM yet gets this server:

```json
{
  "mcp": {
    "foreverlm": {
      "type": "remote",
      "url": "https://plugin.foreverlm.com/mcp",
      "enabled": true
    }
  }
}
```

Leave OAuth on. Turning it off makes Kilo ignore the grant. Always-on iCloud access is only for when ForeverLM has quit; with ForeverLM in the menu bar, Kilo reaches the library without it.

## Antigravity

Google Antigravity connects to ForeverLM either through the official plugin or directly as a remote MCP server.

### Antigravity plugin

The official ForeverLM plugin bundles the remote Streamable HTTP server, eight skills, and agent rules.

Once published in the Marketplace, install it directly:

```bash
agy plugin install foreverlm@antigravity-plugins-partners
```

For local testing or development, link the plugin from a local checkout:

```bash
mkdir -p ~/.gemini/config/plugins/
ln -s /path/to/foreverlm-plugins/plugins/foreverlm ~/.gemini/config/plugins/foreverlm
```

On first use, complete Sign in with Apple when prompted.

### Direct MCP config

If you prefer to configure only the remote MCP endpoint without the bundled skills:

1. In Web Studio, choose **MCP** in Chat and authorize always-on iCloud access. **MCP ✓** confirms it is ready.
2. Open `~/.gemini/config/mcp_config.json` (create it if it is missing) and add ForeverLM under `mcpServers`:

```json
{
  "mcpServers": {
    "foreverlm": {
      "url": "https://plugin.foreverlm.com/mcp"
    }
  }
}
```

If the file already lists other servers, add the `foreverlm` entry beside them.
3. Restart Antigravity, or reload its MCP servers from **Additional Options (…) → MCP Servers**.
4. When Antigravity asks you to sign in to ForeverLM, complete Sign in with Apple. Antigravity receives the sign-in on this Mac, so the ForeverLM page names the destination as **an app on this computer** and says ForeverLM has not reviewed it. Continue when you started the connection from Antigravity yourself.
5. Ask the agent to call `get_mcp_status`.

Use the `/mcp` address, not `/sse`: Antigravity speaks Streamable HTTP and not the older SSE transport.

## Meta Muse custom connector

Muse has no settings screen for custom connectors; it builds one when you ask it to in a chat.

1. In Web Studio, choose **MCP** in Chat and authorize always-on iCloud access. **MCP ✓** confirms it is ready.
2. In the Mac app, open **Settings → MCP** and choose **Copy prompt** on the **Meta Muse** row.
3. Open [muse.ai](https://muse.ai), start a chat, and paste the prompt. It asks Muse to build a Custom Connector named **ForeverLM** for `https://plugin.foreverlm.com/mcp`.
4. Complete Sign in with Apple on the ForeverLM page Muse hands you. The page names Muse as the app you return to.
5. Approve the connector's access when Muse asks, and let Muse save it as a skill so later tasks can use it.

ForeverLM is not in Muse's connector directory, so it runs as a custom connector, which Meta does not review.

## Other assistants

Grok users should follow [Grok custom connector](#grok-custom-connector) instead of copying a prompt.

Any assistant or agent that speaks MCP over HTTP with OAuth can connect on its own: give it `https://plugin.foreverlm.com/mcp`. It registers itself, and you sign in with Apple on a ForeverLM page that names the app you will be sent back to. If ForeverLM does not recognise that app, the page says so; continue only when you started the connection from that app yourself.

For an assistant without its own row, the Mac app's **Settings → MCP** has an **Other assistant** row. Its prompt names no product: it tells the assistant to add the server with its own MCP command, config file, or custom-connector screen, to use OAuth without a client ID, and to say plainly if it cannot reach remote MCP servers.

1. Open Web Studio and choose **MCP** in Chat.
2. Authorize always-on iCloud access and wait for **MCP ✓**.
3. In the Mac app's **Settings → MCP**, select **Copy prompt** on the assistant's row (**ChatGPT** for Codex, or **Gemini**), or on **Other assistant** for any other. Claude Code has [its own plugin](#claude-code-plugin).
4. Paste the prompt into that assistant.
5. Let the assistant complete the setup, then approve the connection when ForeverLM asks.

## Troubleshooting

**Your AI says hosted MCP is not connected:** Open [always-on MCP setup](https://app.foreverlm.com/mcp-connect.html), authorize iCloud, and then retry in a new conversation.

**Setup did not finish:** Return to Web Studio, choose **MCP**, and retry the separate iCloud authorization. The Mac and Web Studio do not need to remain open afterward.
