// MCPToolRegistry: the pages tool definitions: each tool's name, description and schema.
import Foundation

extension MCPToolRegistry {

    static var pagesToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "list_docs",
                description: "List canonical Markdown Docs. Omit notebook_id for the global collection, or pass an explicit Notebook ID to list only Docs linked to that Notebook. A Doc whose kind is google_doc, claude_artifact or codex_site is a linked page — a Google Doc, a Claude artifact or a Codex site: read-only here, with its URL in linked_url. space_id and space_name name the learner's space of pages the Doc is in (list_spaces), null when it is in none.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Optional Notebook ID from list_notebooks."],
                    ],
                ]
            ),
            MCPToolDef(
                name: "create_doc",
                description: "Create one globally addressable Markdown Doc. Only for a document the learner asked for or that has no existing home: material meant for a Doc that already exists — integrate this, fold that in, update the report — belongs in that Doc through edit_doc (or write_doc for a short one), never in a new companion Doc. A home Notebook is organizational only; notebook_ids controls every Notebook that uses the same canonical document. Markdown may link to another Doc as [Title](foreverlm://doc/<doc_id>) and to a notebook as [Title](foreverlm://notebook/<notebook_id>); ForeverLM opens those in place. Cite with footnotes, never in the prose: put a marker after the claim — `…rare in aging human brain.[^1]` — and write the note at the end of the Markdown as the source's title linked to it, with a short byline after a dash: `[^1]: [Ultra-sensitive sequencing reveals an age-related increase in somatic mitochondrial mutations](https://doi.org/10.1371/journal.pgen.1003794) — Kennedy et al., PLoS Genet, 2013`. One note may name several sources, and a library source without a web address is linked as [Title](foreverlm://source/<source_id>). Never write an author-year citation such as (Kennedy et al., 2013), linked or not, and never close with a Sources or References list: the notes are the Doc's sources. ForeverLM draws the marker as a small number in the sentence; pointing at it shows each source its note names, with a check when the source is already in the Doc's library (by URL, DOI or arXiv id — a team Doc asks the team library, a Doc in My Library asks My Library) and Add to Sources when it is not.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "title": ["type": "string", "description": "Doc title."],
                        "home_notebook_id": ["type": "string", "description": "Optional organizational home Notebook ID."],
                        "notebook_ids": ["type": "array", "items": ["type": "string"], "description": "Notebooks to link. The home Notebook is added automatically."],
                        "markdown": ["type": "string", "description": "Initial complete Markdown content. Defaults to empty."],
                        "is_draft": ["type": "boolean", "description": "Whether the new Doc starts as a draft. Defaults to false (Production)."],
                    ],
                    "required": ["title"],
                ]
            ),
            MCPToolDef(
                name: "read_doc",
                description: "Read a canonical Markdown Doc and its SHA-256 revision. Omit start/length for the complete body, or page through a large Doc by character range without copying it into chat context. Pass the revision to write_doc before replacing it. For a linked page (kind google_doc, claude_artifact or codex_site) the body is ForeverLM's read-only text copy and the result carries linked_url.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "start": ["type": "integer", "minimum": 0, "description": "Optional zero-based character offset."],
                        "length": ["type": "integer", "minimum": 1, "maximum": 50000, "description": "Optional number of characters to return (maximum 50,000)."],
                        "resolve_references": ["type": "boolean", "description": "Return the Markdown with the notes grammar resolved, as a reader outside ForeverLM sees it: each ((id)) block reference as that block's words, each {{embed: ((id))}} as the block and what is nested under it, [[Title]] and #tag links as their words, and the ` ^id` block markers removed. For reading only: edit_doc and write_doc work on the stored Markdown, which read_doc returns without it; start and length then count in the resolved text. Defaults to false."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "list_doc_chats",
                description: "List the chats a Doc's passages started, with the exact quote each conversation was opened on. Use this to find the conversation that already covered a passage instead of starting a second one about it.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "link_doc_passage_to_chat",
                description: "Record that a chat session is about a specific passage of a Doc. The app writes this automatically when a passage is highlighted and Chat is opened on it; call it when a conversation arrived at a Doc some other way, so the Doc shows the discussion its passage produced.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "session_id": ["type": "string", "description": "Chat session ID from get_review_sessions."],
                        "quote": ["type": "string", "description": "The exact passage the conversation is about. Matched against the current Doc to position the link; a quote the Doc no longer contains still links, without a position."],
                        "section_title": ["type": "string", "description": "Optional heading the passage sits under."],
                    ],
                    "required": ["doc_id", "session_id", "quote"],
                ]
            ),
            MCPToolDef(
                name: "list_doc_comments",
                description: "List the comment threads on a Doc — the page's Comments panel in ForeverLM — in the order of their passages: each thread's comment_id, the quote (the words of the page it is about), whether it is resolved, and its messages oldest first (comment_id, author, by_assistant, body, created_at, updated_at). The page marks each open thread's words; a resolved thread is listed under Resolved and no longer marked. Pass include_resolved false to list only open threads.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "include_resolved": ["type": "boolean", "description": "Include resolved threads. Defaults to true."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "comment_on_doc",
                description: "Comment on a Doc as its Comments panel does, signed Assistant (never as the learner). With doc_id and quote, start a thread on those words of the page: quote them exactly as they read, a phrase or a sentence or two (at most 1,000 characters); the page marks the first place they occur, and a thread whose words are not in the page says Original text unavailable. With reply_to (a comment_id from list_doc_comments), reply in that comment's thread instead; doc_id and quote are then not needed. A team's page is refused: the learner comments there in the app. Use it when the learner asks for comments on a page, or to answer a thread they started.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs, for a new thread."],
                        "quote": ["type": "string", "description": "The exact words of the page the new thread is about."],
                        "body": ["type": "string", "description": "The comment's words."],
                        "reply_to": ["type": "string", "description": "Optional comment_id from list_doc_comments: reply in that comment's thread instead of starting one."],
                    ],
                    "required": ["body"],
                ]
            ),
            MCPToolDef(
                name: "update_doc_comment",
                description: "Change one comment on a Doc: body rewrites its words (only when the learner asks, for a comment that is not the assistant's own), resolved true resolves its thread and false reopens it (a resolved thread is no longer marked in the page and moves under Resolved in Comments). Pass body, resolved, or both. A team's page is refused.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "comment_id": ["type": "string", "description": "comment_id from list_doc_comments."],
                        "body": ["type": "string", "description": "Optional new words for the comment."],
                        "resolved": ["type": "boolean", "description": "Optional: true resolves the comment's thread, false reopens it."],
                    ],
                    "required": ["comment_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_doc_comment",
                description: "Delete a comment on a Doc, as the Comments panel's Delete comment does: its replies remain, and when it was the comment that opened its thread, the first reply opens the thread from then on with the same passage. whole_thread true deletes the thread the comment is in and every message in it (Delete thread). Cannot be undone. A team's page is refused. Confirm with the learner first unless the comment is the assistant's own.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "comment_id": ["type": "string", "description": "comment_id from list_doc_comments."],
                        "whole_thread": ["type": "boolean", "description": "Delete the comment's whole thread instead of the one comment. Defaults to false."],
                    ],
                    "required": ["comment_id"],
                ]
            ),
            MCPToolDef(
                name: "unlink_doc_chat",
                description: "Forget one passage-to-chat link from list_doc_chats. The Doc and the conversation both survive; only the claim that they are related is removed.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "link_id": ["type": "string", "description": "link_id from list_doc_chats."],
                    ],
                    "required": ["link_id"],
                ]
            ),
            MCPToolDef(
                name: "write_doc",
                description: "Revision-safely replace a Doc's canonical Markdown — the whole body, so only for a short Doc or a complete rewrite. To change parts of a Doc, especially a long one whose body would not fit in a tool call, use edit_doc instead. Every linked Notebook immediately sees the same edit. A published Doc's page is not re-rendered unless publish is true: without it the result says the page is stale and publish_doc updates it; with it a Doc that already has a page gets the page updated in the same call, at the same address with the same readers (a Doc with no page is not published by it). Refused for a linked page (kind google_doc, claude_artifact or codex_site), whose text is edited where it lives — the refusal says how to refresh ForeverLM's copy (link_page with text), make it an editable Doc (unlink_page), or make it ForeverLM's own published page (adopt_page). Markdown may link to another Doc as [Title](foreverlm://doc/<doc_id>) and to a notebook as [Title](foreverlm://notebook/<notebook_id>); ForeverLM opens those in place. Cite with footnotes, never in the prose: put a marker after the claim — `…rare in aging human brain.[^1]` — and write the note at the end of the Markdown as the source's title linked to it, with a short byline after a dash: `[^1]: [Ultra-sensitive sequencing reveals an age-related increase in somatic mitochondrial mutations](https://doi.org/10.1371/journal.pgen.1003794) — Kennedy et al., PLoS Genet, 2013`. One note may name several sources, and a library source without a web address is linked as [Title](foreverlm://source/<source_id>). Never write an author-year citation such as (Kennedy et al., 2013), linked or not, and never close with a Sources or References list: the notes are the Doc's sources. ForeverLM draws the marker as a small number in the sentence; pointing at it shows each source its note names, with a check when the source is already in the Doc's library (by URL, DOI or arXiv id — a team Doc asks the team library, a Doc in My Library asks My Library) and Add to Sources when it is not.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "markdown": ["type": "string", "description": "Complete Markdown content."],
                        "expected_revision": ["type": "string", "description": "Exact revision returned by read_doc."],
                        "publish": ["type": "boolean", "description": "When the Doc has a published page, update it with this body in the same call (same address, same readers). Ignored for a Doc that is not published. Defaults to false."],
                    ],
                    "required": ["doc_id", "markdown", "expected_revision"],
                ]
            ),
            MCPToolDef(
                name: "edit_doc",
                description: "Change parts of a Doc in place without re-emitting it: each edit names the exact existing text to find and the text to put there, applied in order and all-or-nothing, and append adds Markdown at the end. This is the way to integrate, fold in, update, correct or extend an existing Doc of any length — a 200,000-character report is edited in one call that carries only the passages that change. Every find must occur exactly once (pass replace_all to change every occurrence; give more surrounding text to disambiguate); an edit that matches nowhere or in several places changes nothing and says which. Quote find text exactly as read_doc returned it, whitespace and Markdown markers included. Requires the revision from read_doc. The learner may be typing in the Doc meanwhile: when it changed after that read, the edits are applied to its newer text as long as every find still matches exactly once, and the result says doc_changed_meanwhile; an edit whose own passage changed is refused and nothing is saved. Refused for a linked page (the refusal says how to refresh ForeverLM's copy with link_page, make it an editable Doc with unlink_page, or make it ForeverLM's own published page with adopt_page). Every linked Notebook sees the same edit. A published Doc's page is not re-rendered unless publish is true: without it the result says the page is stale and publish_doc updates it; with it a Doc that already has a page gets the page updated in the same call.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "edits": [
                            "type": "array",
                            "description": "Targeted replacements, applied in order. May be empty when only append is used.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "find": ["type": "string", "description": "Exact existing text to replace. Must occur exactly once unless replace_all is true."],
                                    "replace": ["type": "string", "description": "Text to put in its place. An empty string deletes the found text."],
                                    "replace_all": ["type": "boolean", "description": "Replace every occurrence of find instead of requiring a single match. Defaults to false."],
                                ],
                                "required": ["find", "replace"],
                            ],
                        ],
                        "append": ["type": "string", "description": "Optional Markdown appended at the end of the Doc, after the edits, on a new line."],
                        "publish": ["type": "boolean", "description": "When the Doc has a published page, update it with the edited body in the same call (same address, same readers). Ignored for a Doc that is not published. Defaults to false."],
                        "expected_revision": ["type": "string", "description": "Exact revision returned by read_doc. A newer revision does not refuse the edit by itself; the find texts are checked against the newer body."],
                    ],
                    "required": ["doc_id", "expected_revision"],
                ]
            ),
            MCPToolDef(
                name: "update_doc",
                description: "Rename a Doc, change Draft/Production status, archive or restore it, hide or show it, change its optional home Notebook, or replace its complete Notebook-link set without copying the document. Omit a field to keep it unchanged; pass an empty home_notebook_id to clear the home. Archiving keeps the Doc or Site whole — body, page and Notebook links — and only takes it off the Docs and Sites lists, which show it again under Archived. Hiding is the learner's view rather than the record's state: the record does not change and no teammate sees it, but every Mac signed into the account hides it; the lists show it again only under Hidden.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "title": ["type": "string", "description": "Optional new title."],
                        "home_notebook_id": ["type": "string", "description": "Optional new home Notebook; empty clears it."],
                        "notebook_ids": ["type": "array", "items": ["type": "string"], "description": "Optional complete replacement Notebook-link set."],
                        "is_draft": ["type": "boolean", "description": "Optional Draft status. False marks the Doc as Production."],
                        "is_archived": ["type": "boolean", "description": "Optional: true archives the Doc or Site, false restores it to the list. Nothing else about it changes."],
                        "is_hidden": ["type": "boolean", "description": "Optional: true hides the Doc or Site from the Docs and Sites lists on every Mac signed into this account, false shows it again. The record, its page and its team copies are untouched; only the hide itself syncs."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_doc",
                description: "Move a Doc to the Trash — the Docs pane's Move to Trash. The Doc's Markdown body and its Notebook links go with it and every linked Notebook stops seeing it; sources and chats are untouched. For a linked page (kind google_doc, claude_artifact or codex_site) this only removes the entry from Docs or Sites; the page itself is never touched. This cannot be undone through MCP, so call list_docs or read_doc first and confirm the title with the learner before deleting.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "list_doc_versions",
                description: "List the earlier versions of a Doc that this Mac keeps — the page's Page activity in ForeverLM — newest first: each one's version_id, saved_at, reason (what replaced that body: learner_edit, assistant_edit, another_device or restore), the app's summary of it and its size in bytes, with the current body's revision and size. A version is kept when an assistant or a restore replaces the body, after every ten minutes of the learner's typing, and when the page loses more than half its text at once; a page keeps at most 100 versions and 50 MB. Versions are this Mac's alone: another Mac, the iPhone and the web keep none of these. Pass version_id to read that version's Markdown, whole or by character range with start and length as read_doc pages a body. restore_doc_version makes one the page again.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "version_id": ["type": "string", "description": "Optional version_id from this list: return that version's Markdown as well."],
                        "start": ["type": "integer", "minimum": 0, "description": "Optional zero-based character offset into the version_id's Markdown."],
                        "length": ["type": "integer", "minimum": 1, "maximum": 50000, "description": "Optional number of characters of the version_id's Markdown to return (maximum 50,000)."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "restore_doc_version",
                description: "Make an earlier version of a Doc its body again — Restore This Version in the page's Page activity on this Mac. The version (from list_doc_versions) is written through the ordinary save over the page's current body, which is kept as a version first: the answer names it as replaced_body_version_id, and restoring that id undoes the restore. Pass expected_revision from read_doc or list_doc_versions to refuse the restore when the page changed since you looked; without it the restore goes over whatever the page holds now. Refused for a team's page and for a linked page (kind google_doc, claude_artifact, codex_site or foreverlm_site), as in the app, and for an audio overview or a mnemonic reading, whose Markdown write_doc does not change either. A published Doc's page is not re-rendered unless publish is true. Versions are this Mac's, so only the Mac that kept them can restore one. Confirm with the learner before restoring over their page.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                        "version_id": ["type": "string", "description": "version_id from list_doc_versions."],
                        "expected_revision": ["type": "string", "description": "Optional revision from read_doc or list_doc_versions' current: the restore is refused when the page no longer has it."],
                        "publish": ["type": "boolean", "description": "When the Doc has a published page, update it with the restored body in the same call (same address, same readers). Ignored for a Doc that is not published. Defaults to false."],
                    ],
                    "required": ["doc_id", "version_id"],
                ]
            ),
            MCPToolDef(
                name: "list_spaces",
                description: "List the learner's spaces of pages: the Spaces in the sidebar of ForeverLM's Space, which group pages around a topic or a project. Each space has an id, a name (a leading emoji is its icon) and the docs in it by title, each with its id, title, kind, is_hidden and updated_at; pages in the Trash are left out, and the spaces in the Space's Trash are listed under in_trash (id, name, trashed_at), their pages in no space until restored. A page, linked Google Doc, site or reading is in one space at most, or in none. Spaces are the learner's own grouping: they change nothing about a Doc and follow the learner's account to their other devices. The teams are the shared spaces and are listed by list_teams, not here. update_space changes spaces; list_docs names each Doc's space.",
                inputSchema: ["type": "object", "properties": [:] as [String: Any], "required": [] as [String]]
            ),
            MCPToolDef(
                name: "update_space",
                description: "Change the learner's spaces of pages, the Spaces in the sidebar of ForeverLM's Space (list_spaces lists them). action create makes a space called name, moves doc_ids into it when given, and answers its id; rename gives space_id the name; trash puts space_id in the Space's Trash, where it leaves the sidebar and its pages stay in All, in no space, and restore brings it back with them; delete deletes space_id for good, and the pages in it stay, listed in All; move_docs moves doc_ids into space_id, each out of the space it was in, since a page is in one space at a time; remove_docs takes doc_ids out of whatever space each is in. Only the learner's own pages, linked Google Docs, sites and readings in no notebook can join a space, not a team's record, an animation or an audio overview. A space changes nothing about a Doc, and the change follows the learner's account to their other devices.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "action": ["type": "string", "enum": ["create", "rename", "trash", "restore", "delete", "move_docs", "remove_docs"], "description": "What to change."],
                        "space_id": ["type": "string", "description": "Space ID from list_spaces. Required for rename, trash, restore, delete and move_docs."],
                        "name": ["type": "string", "description": "The space's name, for create and rename. A leading emoji is its icon."],
                        "doc_ids": ["type": "array", "items": ["type": "string"], "description": "Doc IDs from list_docs: the pages to move in (create, move_docs) or take out of their space (remove_docs)."],
                    ],
                    "required": ["action"],
                ]
            ),
            MCPToolDef(
                name: "link_page",
                description: "Put a page in ForeverLM from its link — the app's Link a Google Doc… in Docs and Link a Site… in Sites: a Google Doc (docs.google.com/document/d/…) lands in Docs; a Claude artifact (claude.ai/code/artifact/… or claude.ai/public/artifacts/…) or a Codex site (….chatgpt.site) lands in the Sites section. The page opens in ForeverLM as itself and the entry is read-only here (write_doc refuses it). ForeverLM takes the page's title and a text copy for chat and review when the doc is next opened in the app — a Google Doc's export, or the visible text of a rendered artifact or site — so until then read_doc returns an empty body and the title is the placeholder unless one is passed. If you can read the page yourself (Claude Code can read its own artifacts), pass its content as text so the copy is there at once. Linking a page that is already in Docs or Sites returns the existing entry, and when text is passed replaces ForeverLM's text copy with it — the way to refresh the copy after editing the page in Claude or Codex. Anything else — a Sheet, a Drive file, a site on its own domain, any other website — is refused with the reason; import those with add_source instead.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "url": ["type": "string", "description": "The page's link: a docs.google.com/document URL, a claude.ai artifact URL, or a chatgpt.site URL."],
                        "title": ["type": "string", "description": "Optional title. Omit to adopt the page's own title when the app next opens it."],
                        "text": ["type": "string", "description": "Optional initial text copy — the page's content as Markdown or plain text — held for chat and review until the app refreshes it from the page."],
                        "home_notebook_id": ["type": "string", "description": "Optional home Notebook ID from list_notebooks."],
                        "notebook_ids": ["type": "array", "items": ["type": "string"], "description": "Notebooks that use this Doc as context. The home Notebook is added automatically."],
                    ],
                    "required": ["url"],
                ]
            ),
            MCPToolDef(
                name: "unlink_page",
                description: "Make a linked page an editable Markdown Doc again — the inverse of link_page. ForeverLM's stored text copy becomes the Markdown body; the Doc keeps its id, title and Notebook links, and write_doc accepts it from then on. The page itself is not touched. Refused for a Doc that is not a linked page.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs, with kind google_doc, claude_artifact or codex_site."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "adopt_page",
                description: "Make a linked page ForeverLM's own: in one call the linked Codex site, Claude artifact or Google Doc is unlinked into a Markdown Doc and published as a page on foreverlm.com, at the address the result returns, where write_doc and edit_doc with publish edit it from then on — from Codex, Claude or the app. The body is ForeverLM's text copy of the page unless markdown is passed; pass the page's real Markdown whenever you have it (Codex built the site, so it knows what is on it), because the text copy is what the rendered page said and not its source. readers and slug are publish_doc's. Refused for a Doc that is not a linked page, and — with nothing changed — when the Mac is not signed in with Apple. The original page is never touched; only ForeverLM's entry changes.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs, with kind codex_site, claude_artifact or google_doc."],
                        "markdown": ["type": "string", "description": "Optional. The page's complete content as Markdown, used as the Doc's body instead of ForeverLM's text copy."],
                        "readers": ["type": "array", "items": ["type": "string"], "description": "Optional. Email addresses the page is shared with; omit or pass an empty list for a page anyone with the link can read."],
                        "slug": ["type": "string", "description": "Optional custom address, the part after foreverlm.com/share/: 3–64 lowercase letters, digits and single hyphens."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "link_google_doc",
                description: "Put a Google Doc (docs.google.com/document/d/…) or another page in ForeverLM from its link, read-only, as Link a Google Doc… in Docs does. This is the older name of link_page and does exactly what it does.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "url": ["type": "string", "description": "A docs.google.com/document link — share, edit or view URL."],
                        "title": ["type": "string", "description": "Optional title. Omit to adopt the Google Doc's own title when the app next opens it."],
                        "home_notebook_id": ["type": "string", "description": "Optional home Notebook ID from list_notebooks."],
                        "notebook_ids": ["type": "array", "items": ["type": "string"], "description": "Notebooks that use this Doc as context. The home Notebook is added automatically."],
                    ],
                    "required": ["url"],
                ]
            ),
            MCPToolDef(
                name: "unlink_google_doc",
                description: "Make a linked page, such as a linked Google Doc, an editable Markdown Doc again; the page itself is not touched. This is the older name of unlink_page and does exactly what it does.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs, with a linked kind."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "publish_doc",
                description: "Publish a Doc as a page on foreverlm.com, or update the page it already has — the app's Publish to foreverlm.com…. By default anyone with the returned link can read the page; pass readers to share it with specific people instead, who enter their email address on the page and follow the link that is sent to them. The page is unlisted, and only the learner's ForeverLM account can update or take it down. It is rendered from the Doc's Markdown: cited sources stay as links and reference lines become cards; foreverlm:// links are unwrapped to their text and attached pictures are not published. Republishing keeps the same address (unless slug is passed) and, unless readers is passed, the same readers. Refused for a linked page and when the Mac is not signed in with Apple.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs or create_doc."],
                        "slug": ["type": "string", "description": "Optional. A custom address for the page, the part after foreverlm.com/share/: 3–64 lowercase letters, digits and single hyphens (for example obesity-landscape-2026). Omit to keep the current address, which is a random twelve-character one on a first publish. Passing a new slug moves the page there and its old address forwards; an address another page holds is refused."],
                        "readers": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "Optional. The email addresses the page is shared with (at most 200). Only these people can open it: each enters their address on the page and follows the link emailed to them, and the page remembers them for thirty days. Pass an empty list to open the page to anyone with the link. Omit to leave the current readers as they are. Removing an address shuts that reader out at once. list_docs reports the current list as published_readers.",
                        ],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "unpublish_doc",
                description: "Take down a Doc's page on foreverlm.com so its link stops working — the app's Unpublish. The Doc itself stays in the library. A Doc that is not published is not an error.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "doc_id": ["type": "string", "description": "Doc ID from list_docs."],
                    ],
                    "required": ["doc_id"],
                ]
            ),
            MCPToolDef(
                name: "save_site",
                description: "Save a website — HTML, CSS, JavaScript and images you wrote — in the learner's ForeverLM library, or change one saved before. This is how a chat makes an actual site rather than a Doc. The site is kept in the library and syncs through the learner's own iCloud; it opens in the app's Sites section as itself, and chat can read its text. Nothing is put on the web: ForeverLM keeps sites in the library and never hosts one. A page the learner published elsewhere can be linked with link_page. Pass html for a one-page site, or files for several (index.html at the root is required; paths are relative, e.g. css/site.css, and are referenced from the HTML with relative links); or pass repository (owner/repo, read through the learner's GitHub plugin, text files only) with repository_path and ref to save a folder of a repo — the commit is recorded. Or pass folder, a folder on the Mac that answers (get_mcp_status names it; in Desktop, Documents, Downloads or the library), to save everything in it as the whole site in one call — the way a walkthrough or explainer built in Claude or Codex comes in, however many files it has. Saving the same folder again with site replaces every file, so a re-export never leaves a stale one. A folder with no index.html at its root but pages below it gets a start page listing them. Links between its files must be relative to the folder (../shared.css, not /assets/shared.css or a path above the folder). For recall, give each figure an id and a data-recall attribute holding the question it answers (data-recall=\"Draw the 2,048 positions for a small cell\"). ForeverLM schedules every marked figure and lists the due ones under Figures to recall in Memory's Review, which opens the page with them named in its address (?recall=<id>,<id>). ForeverLM covers those figures itself, asks each one's question and uncovers it on a tap, so the page needs no recall mode of its own; a page that has one keeps it when it is marked data-recall-mode=\"page\" on its body or hides the named figures itself, and reports each grade with window.postMessage({foreverlmRecall: {figure: '<id>', grade: 'got' | 'partly' | 'missed'}}, '*'). A card can also show one figure alone, given foreverlm-site://<id>/?figure=<element-id> in front_images or back_images. Every page runs in a sandbox: its own files and https resources load, scripts run, forms and links work, but localStorage, cookies and same-origin storage throw, so write pages that work without them (wrap storage in try/catch). To show a source from the learner's library, write a link to foreverlm://source/<source-id> (the id from list_sources or search_sources) with the source's title as its text, standing alone as the only content of its p, li, td or div. ForeverLM draws it as the library's banner card — the source's own thumbnail, its title, and author · venue · year: the Mac renders each source's thumbnail and stores it with the site under foreverlm/, together with the card script the pages load, so the cards are part of the site; in the app a card opens Reader beside the site. A source the library holds can equally be linked by its own web address — its DOI, arXiv, publisher, YouTube or podcast page — as an ordinary https link: ForeverLM matches every address the pages link against the library (by URL, DOI or arXiv id) and draws the same card for a match; an address the library does not hold is simply the page it names. Prefer that form for a paper or page with a web address, and foreverlm://source/<id> for a source with no web address (a local PDF, a book chapter, notes). The result's linked_addresses lists the addresses that matched. Never draw your own source cards, thumbnails or Open in Reader buttons, leave the foreverlm/ files alone (they are regenerated on every save), and check unresolved_sources in the result for ids no source answers to. To change a saved site, pass site (its site_id) and only the files that change: every other file is kept as it is, so never read back or re-send files you are not changing. read_site_file without a path lists the site's files; with a path it returns one file's current text. Pass remove_files to drop files, or replace_all true to make the passed files the whole site. A new site needs index.html; an update keeps the stored one unless a new one is passed. A site kept in the library can be up to 45 MB in all, so it syncs with the record. A slide or a deck is not a site: make it with save_slides. Returns the site_id and the site's library address.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "title": ["type": "string", "description": "What the site is called in ForeverLM. Required for a new site; optional when updating one."],
                        "html": ["type": "string", "description": "The entry page (index.html) as a complete HTML document. Use this for a one-page site; use files when the site has more than one file."],
                        "files": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "path": ["type": "string", "description": "The file's path inside the site: index.html, about.html, css/site.css, img/logo.png. Letters, digits, dots, hyphens and underscores; no dot segments."],
                                    "content": ["type": "string", "description": "The file's text (HTML, CSS, JavaScript, SVG, JSON). Pass exactly one of content and content_base64."],
                                    "content_base64": ["type": "string", "description": "The file's bytes as base64, for an image or font."],
                                ],
                                "required": ["path"],
                            ],
                            "description": "The site's files, at most 200 and 10 MB in all, 2 MB each. Must include index.html at the root unless html is passed.",
                        ],
                        "repository": ["type": "string", "description": "Optional. Read the files from a GitHub repository instead of passing them: owner/repo, or a github.com URL, from list_github_repositories. Text files only; images in the repo are skipped and named in the result."],
                        "repository_path": ["type": "string", "description": "Optional. The folder inside the repository that holds the site's index.html, such as site or docs/public. Defaults to the repository root."],
                        "ref": ["type": "string", "description": "Optional. The branch, tag or commit to read; defaults to the repository's default branch."],
                        "folder": ["type": "string", "description": "Optional. A folder on the Mac that answers, such as ~/Downloads/walkthroughs: every file in it (hidden files left out) becomes the site, replacing all the stored files when site is passed. Instead of html, files or repository."],
                        "site": ["type": "string", "description": "Optional. The site to change: its site_id from an earlier save_site or the Sites list. Omit to save a new site."],
                        "remove_files": ["type": "array", "items": ["type": "string"], "description": "Optional, updates only. Stored files to drop from the site, by path. Ignored when replace_all is true."],
                        "replace_all": ["type": "boolean", "description": "Optional, default false. On an update, make the passed files the whole site and drop every stored file not passed. Off, an update keeps the stored files it does not name."],
                        "home_notebook_id": ["type": "string", "description": "Optional. The Notebook the new site's Sites entry belongs to, from list_notebooks."],
                        "notebook_ids": ["type": "array", "items": ["type": "string"], "description": "Optional. Further Notebooks the entry is linked to."],
                    ],
                ]
            ),
            MCPToolDef(
                name: "read_site_file",
                description: "Read a site or animation kept in the library. With path, one file — the current index.html before changing it, a stylesheet, a script; text comes back as content, an image as content_base64. Without path, the list of its files. Read only the files you are about to change: save_site and save_animation keep the rest.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "site": ["type": "string", "description": "The site's site_id from save_site or the Sites list (or an animation_id); its foreverlm-site:// address also resolves."],
                        "path": ["type": "string", "description": "Optional. The file's path inside the site, such as index.html or css/site.css. Omit to list the site's files."],
                        "byte_offset": ["type": "integer", "minimum": 0, "description": "With path, return a bounded content_base64 chunk from this byte offset. Start at zero and follow next_byte_offset until absent. For media too large to read inline."],
                    ],
                    "required": ["site"],
                ]
            ),
            MCPToolDef(
                name: "replace_site_text",
                description: "Change one passage of a site kept in the library without rewriting the page — the app's Change action on a selection in an open Site. Pass find, the text as it reads on the page (one line, or several consecutive lines such as a kicker and the heading under it; entities decoded, whitespace as rendered), and replace, the new text. ForeverLM reads the stored page, finds the passage in its HTML source — the text between tags, joined across inline markup; scripts, styles, comments and attributes never match — replaces exactly that text with the new one encoded, and saves the site with every other file kept. The passage must occur exactly once: the call is refused with the count when it appears more often (pass a longer passage) and when it is not in the source (text a script drew, or text changed since it was read). With as many lines in replace as in find, each line changes in place; otherwise the first matched element takes the whole new text and the others are emptied, tags kept. Returns the address, the path and what changed. For a change to markup, a style or a script, use edit_site_file; for a new page or a rewrite, save_site. restore_site_version undoes the change. On a slide: \(Prompts.oneSlideRule)",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "site": ["type": "string", "description": "The site's site_id from save_site or the Sites list (or an animation_id); its foreverlm-site:// address also resolves."],
                        "find": ["type": "string", "description": "The passage as it reads on the page. Several consecutive lines may be passed, one per line."],
                        "replace": ["type": "string", "description": "The new text. Empty removes the passage and keeps its tags."],
                        "path": ["type": "string", "description": "Optional. The page's path inside the site, such as about.html, or the page's foreverlm-site:// address. Defaults to index.html."],
                    ],
                    "required": ["site", "find", "replace"],
                ]
            ),
            MCPToolDef(
                name: "edit_site_file",
                description: "Change one part of a site's or concept card's file in place — the edit to make when the learner says \"change this piece\" of an explainer they have open. Pass site (a site_id or animation_id) and edits, each naming its place one of two ways: element_id, the id of an element in the file, whose whole source (start tag to end tag) is replaced by replace; or find, a piece of the file's own text exactly as read_site_file returns it (markup, CSS or script, character for character), replaced by replace. Each place must be found exactly once; the edits apply in order and all of them or none, in one save; every other character of the file and every other file is kept. Much smaller and faster than passing the page again to save_animation or save_site, and unlike replace_site_text it changes markup, styles and scripts. get_app_context names the card the learner has open, the part their pointer rests on, and that part's source from the file, ready to edit by its id. Where the learner has the card open it redraws in place, keeping their tab and position, with the changed part briefly marked. The files as they stood are kept as a version on this Mac: restore_site_version undoes the change. For an animation, pass change_note with what the learner asked for, in their words: it is kept as feedback the next explainers start from. A quiz's question or answer on a recall part is changed with save_animation's picture_parts, not here. A slide of its own is changed with edit_slide; one on a site or story (an element with data-canvas) keeps to the same rule. \(Prompts.oneSlideRule)",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "site": ["type": "string", "description": "The site_id or animation_id (from get_app_context, save_site, save_animation or list_animations); its foreverlm-site:// address also resolves."],
                        "path": ["type": "string", "description": "Optional. The file's path inside the site, such as styles.css, or a page's foreverlm-site:// address. Defaults to index.html."],
                        "edits": [
                            "type": "array",
                            "minItems": 1,
                            "maxItems": MCPDataStore.maxSiteFileEdits,
                            "description": "The changes, applied in order. Each has replace and exactly one of element_id or find.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "element_id": ["type": "string", "description": "The id attribute of the element to replace whole. It must be in the file as written (an element a script makes at run time is not) and occur once."],
                                    "find": ["type": "string", "description": "A piece of the file's own text, exactly as it is in the file, occurring once. Pass enough of it to name one place."],
                                    "replace": ["type": "string", "description": "What takes its place: for element_id the whole new element (keep its id so it can be changed again), for find the new text. An empty string removes it."],
                                ],
                                "required": ["replace"],
                            ] as [String: Any],
                        ] as [String: Any],
                        "change_note": ["type": "string", "description": "For an animation: what the learner asked to change, in their words. Kept as feedback on the explainer."],
                    ],
                    "required": ["site", "edits"],
                ]
            ),
            MCPToolDef(
                name: "list_site_versions",
                description: "List the earlier versions of a site or a concept card (an animation) that this Mac keeps, newest first: each one's version_id, saved_at, reason (edit: a save was about to change its files; restore: a restore was) and size in bytes. A version is the site's whole set of files as they stood just before save_site, save_animation, edit_site_file, replace_site_text or a restore changed them; a site keeps at most 30 versions and 150 MB, and they are this Mac's alone. restore_site_version makes one the site again.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "site": ["type": "string", "description": "The site_id or animation_id; its foreverlm-site:// address also resolves."],
                    ],
                    "required": ["site"],
                ]
            ),
            MCPToolDef(
                name: "restore_site_version",
                description: "Undo a change to a site or a concept card (an animation): make an earlier version of its files the site again. With no version_id the newest version is restored, which undoes the last change — what to call when the learner says \"undo that\" or \"put it back\". Pass a version_id from list_site_versions to go further back. The files the restore replaces are kept as a version first and named as replaced_version_id, so restoring that id puts the change back. The title, Notebooks and sources are kept as they are. Where the learner has it open it redraws in place. Versions are this Mac's, so only the Mac that kept one can restore it.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "site": ["type": "string", "description": "The site_id or animation_id; its foreverlm-site:// address also resolves."],
                        "version_id": ["type": "string", "description": "Optional version_id from list_site_versions. Omitted, the newest version is restored: the last change undone."],
                    ],
                    "required": ["site"],
                ]
            ),
            MCPToolDef(
                name: "save_animation",
                description: "Save a concept card in ForeverLM, listed under Concepts and shown on Home: one idea as one picture the learner takes in and can then see in their head, still or moving. This is the tool whenever the learner asks for a concept card, a visual explainer or a picture of an idea. The picture comes first, and words make its point: pass description, a sentence or two saying what the picture shows, which ForeverLM shows beside the picture; on the picture itself a short headline and a few words under each part are welcome, never paragraphs. Several cards about one source are a sequence: save them in the order they explain it, the order Concepts lists and reviews them in. Give it as a page you wrote, one video file, or one picture file (png, jpg, gif, webp, svg) with no index.html, which gets a page that shows just the picture and its title. Every concept card carries a quiz, which ForeverLM runs itself on the Mac and the iPhone: it covers the parts you mark, asks each part\u{2019}s question in turn, uncovers the part when the learner taps, and schedules each part on its own from the learner\u{2019}s grade (Missed, Partly, Got It), so a missed part comes back sooner. Mark the 2\u{2013}5 parts that carry the idea, in the order to ask them: on a page you wrote, give each part\u{2019}s element (an SVG <g> or a <div> around it) an id and data-recall=\"<the question it answers>\", and pass quiz_intro, the opening question that asks the learner to picture the whole idea first. For a lone picture, pass picture_parts instead: each part\u{2019}s question and its rectangle as fractions of the picture. Ask why and how a part works, not just what it is called (\"What carries the electrons from complex I to complex III, and why can\u{2019}t they jump?\"), each answerable from the part it covers. The result lists the quiz as saved; check it. An animation is the moving kind: a moving explanation of how something in a source works — the flow of electrons through the electron transport chain, the intermediates of a cycle appearing in turn, which steps happen inside the mitochondrion and which outside, a mechanism with and without a drug — drawn as code you wrote (HTML with inline SVG or Canvas and JavaScript that plays, pauses, scrubs and toggles conditions) or rendered to a video file by a tool such as Manim. The animation is kept in the learner's library and syncs through their own iCloud, plays in the app's Animations section in a sandbox (scripts run; localStorage and cookies throw, so wrap storage in try/catch), and is linked to the sources it explains. Nothing is put on the web. This is the tool whenever the learner wants to see how something works, an animation, a walkthrough of a pathway, or a mechanism in motion: never answer with a Doc, a Site or a static figure instead. Pass html for a one-file animation or files for several (index.html at the root; paths relative). A file may carry content (text), content_base64 (bytes) or local_path (a file on this Mac — the way a video rendered here is saved without travelling through the call; an animation can be up to 45 MB in all, so it syncs with the record). Exactly one video file (mp4, webm, mov, m4v) with no index.html gets a player page written around it. Pass sources — the ids of the papers or articles the animation explains, from list_sources, search_sources_semantic or the chat's attached sources; a foreverlm://source/<id> link or a DOI, arXiv or publisher address the library holds also resolves — so the paper lists its animations and the animation opens its paper; a new animation whose sources resolve to nothing is refused with the tokens, and sources: [] saves an animation about no source. Pass description: two or three sentences on what it shows and how to read it, which becomes what chat, review and search know about it. Draw the mechanism the sources describe, label every step in words, use readable text sizes, prefer SVG with requestAnimationFrame or CSS animation, load nothing from the network unless the sources need it, and add controls (play/pause, a scrubber, a toggle for each condition compared). Every source the page names is a link to that source in ForeverLM, never plain words and never its page on the web: the episode, video, book or paper the card is drawn from (the ids you pass as sources) and each study it cites. Write each as https://foreverlm.com/open/source/<source_id>, the id from list_sources, search_sources_keyword or search_sources_semantic, with ?figure=N, ?page=N, ?q=<words> or ?t=1:35 to open it at that place. The link opens the learner's own copy in Reader beside the card, shows the source's library card when the pointer rests on it, and is drawn as the library's banner card when it stands alone in its p, li or div; never draw your own cards. A PubMed, DOI, publisher, YouTube or podcast address is not that link, even for a source the library holds. A study the library does not hold yet is imported first (import_paper_from_url, which answers with the id the library has or gives it) and then linked the same way; one left as its own web address is imported when the card is saved. The result names what to fix: library_sources_linked_by_web_address lists each web link to a source the library holds with the link to write instead, and the message says when the page names none of the card's sources as a link; fix both with edit_site_file before you finish. An explainer or walkthrough the learner iterated on in another assistant (a distill.pub-style page: prose with a working figure for each step) is a Site: save it with save_site. Memory's Review lists the parts due under Figures to recall and opens the card with them covered (?recall=<id>,<id>); the Quiz in Concepts asks every part (?recall=*). Draw nothing of your own over the parts: ForeverLM covers them. A page with a quiz of its own keeps it when it is marked data-recall-mode=\"page\" on its body, hides the figures its address names itself, and reports each grade with window.postMessage({foreverlmRecall: {figure: '<id>', grade: 'got' | 'partly' | 'missed'}}, '*'). A card can also show one figure alone, given foreverlm-site://<id>/?figure=<element-id> in front_images or back_images. The learner changes a card by pointing at a piece of it and asking, so build it to be changed piece by piece: give every part that stands for something (a shape, a label, an arrow, a group, a step) an id of its own, since edit_site_file replaces a part by its id and get_app_context names the part under the learner's pointer by it; and mark the state of your controls where a browser can read it (aria-selected on the chosen tab, aria-pressed on a toggle, a real input for a scrubber), so the card comes back where the learner left it after a change. Several cards that belong together in an order, up to a whole book, are one story: save it as files with a story.json, and ForeverLM shows it itself on the Mac and the iPhone: a row of cards on top, a further row under any card that has one, one text at a time, and a map of all of it. story.json is {title, ground: \"#rrggbb\", drawings: [\"art.js\"], sources: {key: {id: <source_id>, name}}, chapters: true when the top row is a book\u{2019}s chapters, cards: [...]}; a card is {id, title, words: [one sentence or small paragraph each, at most 40 words], drawing or image, heading (the section it stands under), source: \"key?page=3\", question (asks for it in the quiz), rows: [{id, name, cards: [...]}]}, each row its own line of thought that opens under that card. A new card is drawn as a slide, on white at 16:9: a drawings script defines const DRAWINGS={name: {box: \"0 0 1600 900\", live: t=>`<svg parts at t seconds>`}}, with large pictures and a few short labels, and no title in the picture, since ForeverLM draws the title. \(Prompts.oneSlideRule) In a story that is a card in a row under it. A source gets one summary slide, with the deeper ones in its rows, and only the summary slide has a question. Older stories have drawings on a 400 by 260 canvas (name: t=>`<svg parts>`, or {still, live, control}); they still work, but make no new ones that way. Leave index.html out: it is written from the story. Change a saved story with edit_card_story, and read it with get_card_story. To change one part of an animation saved before (a shape, a label, a colour, a rule, a function), use edit_site_file, not this tool: it carries only the part and the card redraws in place. To add or replace whole files, pass animation (its animation_id) and only the files that change; the other stored files are kept, remove_files drops named ones, replace_all makes the passed files the whole animation, and sources passed on an update replace the linked sources. When the learner asked for the change, pass change_note with what they asked, in their words. The files a change replaces are kept as a version on this Mac: restore_site_version undoes it. Ideas that work together link to each other: pass links, the other concept cards this one builds on, leads to, works with, or is a close-up of, so the learner can walk from card to card (each card shows its links, both ways, under the picture). Name a card by its animation_id from list_animations, or by its exact title when it is saved later in the same batch: the link joins that card once it is saved. On an update, links replace the card\u{2019}s links; omitted, they stay; [] clears them, and an update may pass links alone.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "title": ["type": "string", "description": "What the Animations list and the page call it. Required for a new animation; optional when updating one."],
                        "description": ["type": "string", "description": "One or two sentences that make the card\u{2019}s point: what the picture shows and why it matters. ForeverLM shows it beside the picture wherever the card is (not while its quiz covers the parts), so a picture with labels alone still says what it means; keep it short, never a paragraph of background. Also the text chat, review and search know about it, together with the page's own text. Omitted on an update, the card keeps the one it has."],
                        "html": ["type": "string", "description": "The animation as one complete HTML document (index.html): inline SVG or Canvas, styles and script. Use files when it has more than one file."],
                        "files": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "path": ["type": "string", "description": "The file's path inside the animation: index.html, krebs.js, styles.css, animation.mp4. Letters, digits, dots, hyphens and underscores; no dot segments. With local_path it defaults to the file's own name."],
                                    "content": ["type": "string", "description": "The file's text (HTML, SVG, CSS, JavaScript, JSON). Pass exactly one of content, content_base64 and local_path."],
                                    "content_base64": ["type": "string", "description": "The file's bytes as base64, for a small image or font (at most 2 MB)."],
                                    "local_path": ["type": "string", "description": "A file on this Mac to read the bytes from — a video rendered by Manim or another tool. The Mac reads it; the bytes never travel through this call."],
                                ],
                                "required": ["path"],
                            ],
                            "description": "The animation's files, at most 200. Must include index.html at the root unless html is passed or exactly one video file is passed on its own.",
                        ],
                        "sources": ["type": "array", "items": ["type": "string"], "description": "The sources the animation explains: source ids (or unique prefixes), foreverlm://source/<id> links, or web addresses the library holds (DOI, arXiv, publisher, YouTube). Pass the attached paper's id when animating a paper. An empty list saves an animation about no source. ForeverLM lists these beside the card; where the page itself names one (\"from this episode\", a Studies line), make that name a link, https://foreverlm.com/open/source/<source_id>."],
                        "animation": ["type": "string", "description": "Optional. The animation to update: its animation_id from an earlier save_animation or list_animations. Omit to save a new one."],
                        "remove_files": ["type": "array", "items": ["type": "string"], "description": "Optional, updates only. Stored files to drop, by path. Ignored when replace_all is true."],
                        "replace_all": ["type": "boolean", "description": "Optional, default false. On an update, make the passed files the whole animation and drop every stored file not passed."],
                        "home_notebook_id": ["type": "string", "description": "Optional. The Notebook the new animation's entry belongs to, from list_notebooks."],
                        "notebook_ids": ["type": "array", "items": ["type": "string"], "description": "Optional. Further Notebooks the entry is linked to."],
                        "change_note": ["type": "string", "description": "Optional, updates only. The change the learner asked for, in their words (\"bigger labels, and show the electrons moving\"). It is kept with their feedback on visual explainers, so the daily ones start with it (get_explainer_digest)."],
                        "quiz_intro": ["type": "string", "description": "The quiz's opening question, asked before any part: the learner pictures the whole idea first (\"Picture how a proton gradient turns ATP synthase.\"). Written on the page's body as data-recall-intro, unless the page already has one."],
                        "picture_parts": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "question": ["type": "string", "description": "What the learner should recall about the part this covers; asked before it is uncovered."],
                                    "x": ["type": "number", "description": "The part's left edge, as a fraction of the picture's width (0 to 1)."],
                                    "y": ["type": "number", "description": "The part's top edge, as a fraction of the picture's height (0 to 1)."],
                                    "width": ["type": "number", "description": "The part's width, as a fraction of the picture's width."],
                                    "height": ["type": "number", "description": "The part's height, as a fraction of the picture's height."],
                                ],
                                "required": ["question", "x", "y", "width", "height"],
                            ],
                            "description": "For a concept given as one picture file: the 2\u{2013}5 parts to cover in its quiz, in the order to ask them, at most 12. Passed on an update of a picture concept, they replace its parts. On a page you wrote, mark parts with id and data-recall instead.",
                        ],
                        "links": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "to": ["type": "string", "description": "The other concept card: its animation_id from list_animations or save_animation, or its exact title when it is saved later in the same batch."],
                                    "relation": ["type": "string", "enum": ["builds on", "leads to", "works with", "close-up of"], "description": "How this card stands to the other: builds on (it needs the other card first), leads to (the other card goes on from this one), works with (the two explain one thing side by side), close-up of (this card shows a part of the other bigger)."],
                                    "why": ["type": "string", "description": "Optional. A few words on how the two work together, shown when the learner points at the link."],
                                ],
                                "required": ["to", "relation"],
                            ],
                            "description": "Optional. The concept cards this one works with, at most a handful: the links the learner walks between cards by. On an update they replace the card\u{2019}s links; omitted, they stay; [] clears them.",
                        ],
                    ],
                ]
            ),
            MCPToolDef(
                name: "list_animations",
                description: "List the animations saved in ForeverLM — every one, only those about one source (pass source_id: a source id, a foreverlm://source/<id> link, or a web address the library holds), or only those that live in one Notebook (pass notebook_id). Each entry carries its url, the sources it explains, a summary from its text copy, the concept cards it links to (links), the set of cards it is filed in (set), and the record fields list_docs reports. Listing the whole library also returns sets: the learner's sets of cards in order, each with its animation_ids (save_concept_set). Use it to answer \"is there an animation of this?\" before making another, and to find the animation_id an update needs.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Optional. Only the animations about this source: its id (or a unique prefix), a foreverlm://source/<id> link, or a web address the library holds. They come in the order the learner chose for that source's cards (reorder_concept_cards), or else the order they were made, which is the order they explain the source in; `order` says which."],
                        "notebook_id": ["type": "string", "description": "Optional Notebook ID from list_notebooks: only the animations that live in it or are linked to it. Explaining one of its sources is not enough."],
                    ],
                ]
            ),
            MCPToolDef(
                name: "reorder_concept_cards",
                description: "Set the order of the concept cards about one source: the order Concepts lists them in with that source picked, the order One by One and Quiz go through them, and the order list_animations returns them with source_id. Use it when the learner asks to change the order of a source's cards (\"put the card on the rotor before the one on the gradient\"), in a chat or in a change request from get_explainer_digest. animation_ids may be a subset: the cards named come first, in the given order, and the source's other cards follow in the order they already stand; a card made later follows those. Pass [] to drop the chosen order and go back to the order the cards were made in. Each animation takes an animation_id or the card's link (https://foreverlm.com/open/site/<animation_id>); a card that is not the learner's own card about that source refuses the call and nothing changes. The order is the learner's own and follows their account. Returns the source, order (chosen or made), changed, and cards_in_order.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The source whose cards to put in order: its id (or a unique prefix), a foreverlm://source/<id> link, or a web address the library holds."],
                        "animation_ids": ["type": "array", "items": ["type": "string"], "description": "The cards in the order they should read (first = shown first), each an animation_id from list_animations or the card's link. May be a subset; [] goes back to the order the cards were made in."],
                    ],
                    "required": ["source_id", "animation_ids"],
                ]
            ),
            MCPToolDef(
                name: "save_concept_set",
                description: "Make or change a set of concept cards: a named run of the learner's cards in a chosen order, whatever sources they came from. Concepts lists each set under its name, its cards in the set's order, ahead of the cards in no set, and One by One goes through them that way. Use it when the learner asks for cards to be grouped, or put in the order to learn them in, across sources (\"put these in teaching order\", \"group the mitochondria cards\"): file the cards in sets, one per theme, never write a Page of links to cards. To make a set pass name and animation_ids. To change one pass set_id (from list_animations' sets, or the set's exact name) with any of name (renames it), animation_ids (the set's cards from now on, first to last; a card left out is then in no set) position (where it stands among the sets, 1 = first) and opens_from (the cards in other sets it opens under). Pass set_id with animation_ids [] to delete the set; its cards stay. A card is in one set, so a card named here leaves the set it was in. Each animation takes an animation_id or the card's link (https://foreverlm.com/open/site/<animation_id>); one that is not a concept card of the learner's own refuses the call and nothing changes. Sets are the learner's own and follow their account. Returns the set (set_id, name, position, cards_in_order) and every set in order (sets).",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "set_id": ["type": "string", "description": "The set to change: its set_id from list_animations' sets or an earlier answer of this tool, or its exact name. Omit to make a new set."],
                        "name": ["type": "string", "description": "The set's name, as its heading in Concepts shows it: a few words naming what the cards teach (\"Mitochondrial energy and how to measure it\"). Required for a new set; with set_id it renames the set."],
                        "animation_ids": ["type": "array", "items": ["type": "string"], "description": "The set's cards in the order they should be learned (first = shown first), each an animation_id from list_animations or the card's link. Required for a new set. With set_id it replaces the set's cards; [] deletes the set."],
                        "position": ["type": "integer", "description": "Optional. Where the set stands among the sets, 1 = first. A new set goes last when omitted."],
                        "opens_from": ["type": "array", "items": ["type": "string"], "description": "Optional. The cards in other sets this one opens under, as a deeper run: Concepts then shows it under those cards instead of among the sets at the top. Replaces the ones it has; [] puts the set at the top. To build or rearrange a whole web use edit_concept_web."],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "get_concept_web",
                description: "Read how the learner's concept cards hang together as webs. A web is sets that open from cards: a set at the top is a row of cards in order, and under any of its cards one or more further sets can open, each a row of its own, with no limit on how many or how deep. Without set_id: every set at the top with how many cards it has and how many are deeper under it (top_sets), the cards in no set (not_in_a_set), and the changes undo_concept_web can take back. With set_id: that set and every set under it, in reading order, each with its level, the card it opens under here (under_card), every card it opens from (opens_from) and its cards in order with the sets each one opens (opens). A set that opens from two cards is listed under both, its cards once. Call it before edit_concept_web. What a card shows is in list_animations and read_doc.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "set_id": ["type": "string", "description": "Optional. The set to read down from: its set_id, or its exact name. Omit for the sets at the top and the cards in no set."],
                        "depth": ["type": "integer", "description": "Optional, with set_id: how many levels under the set to list (0 = the set alone). Omit for all of it; a book's web can be hundreds of cards."],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "edit_concept_web",
                description: "Change a web of concept cards in one go: make, rename, refill, move and delete sets, choose the cards a set opens under, and move cards between sets, as many changes as the learner asked for. They are made in order and all together: if one can not be made, none is, and the answer says which. Read the web with get_concept_web first. The cards themselves stay as they are: change what one shows with edit_site_file or save_animation, make a new one with save_animation and then place it here, delete one with delete_animation. When sorting many loose cards, or whenever the learner has not said exactly where things go, call it with preview true, show them the outline and wait for their word. Shape a web so that its top row tells the whole story on its own, in order, and put under a card what a reader with the learner's background would want to open there. Returns what each change did, the ids of new sets (set_ids), sets that ended up empty and so are gone, sets that lost the card they opened from and now stand at the top (now_at_the_top), and edit_id, which undo_concept_web takes.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "changes": [
                            "type": "array",
                            "description": "The changes, first to last. A later one sees what an earlier one did.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "action": ["type": "string", "enum": ["create_set", "change_set", "move_cards", "remove_cards", "delete_set"], "description": "create_set makes a set (name; optional cards, opens_from, before or after, as). change_set changes the set named by set (any of name, cards, opens_from, before or after). move_cards puts cards, in the order given, into set, at its end or beside before_card or after_card; they leave the set they were in, and moving them within one set reorders it. remove_cards takes cards out of their sets. delete_set deletes the set named by set; its cards stay, in no set."],
                                    "set": ["type": "string", "description": "The set to change: its set_id, its exact name, or the as of a set made earlier in this call."],
                                    "as": ["type": "string", "description": "create_set only: a word for the new set, for later changes in this call to name it by."],
                                    "name": ["type": "string", "description": "The set's name, as the learner reads it under the card it opens from: a few words on what its cards explain."],
                                    "cards": ["type": "array", "items": ["type": "string"], "description": "Cards by animation_id or link, in order. In create_set and change_set they are the whole of the set."],
                                    "opens_from": ["type": "array", "items": ["type": "string"], "description": "The cards in other sets that the set opens under. Replaces the ones it has; [] puts it at the top."],
                                    "before": ["type": "string", "description": "Put the set just before this one. Sets at the top, and the sets under one card, are listed in this order."],
                                    "after": ["type": "string", "description": "Put the set just after this one."],
                                    "before_card": ["type": "string", "description": "move_cards only: the card in the set to put them before."],
                                    "after_card": ["type": "string", "description": "move_cards only: the card in the set to put them after."],
                                ],
                                "required": ["action"],
                            ],
                        ],
                        "preview": ["type": "boolean", "description": "Optional, default false. true checks the changes and says what would come of them; nothing is changed."],
                        "note": ["type": "string", "description": "Optional. What the learner asked for, in a few words, kept with the change so it can be told from others when undoing."],
                    ],
                    "required": ["changes"],
                ]
            ),
            MCPToolDef(
                name: "undo_concept_web",
                description: "Take back a change edit_concept_web or save_concept_set made to the learner's sets of concept cards: every set it touched is as it was before. The last change is taken back unless edit_id names another; the last twenty made on this Mac are kept. Refused when one of those sets was changed again since. The cards themselves are never touched.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "edit_id": ["type": "string", "description": "Optional. The change to take back: edit_id from edit_concept_web, or from get_concept_web's changes_to_undo. Omit for the last one."],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "get_card_story",
                description: "Read a story made of cards: one concept card that holds many smaller ones, such as a whole book, as rows of cards with further rows opening under any card. Without card: the story's own fields and an outline, a line a card with its code, id and title, each row under its row id. With card: that card whole (its words, picture, source, links), where it stands, its link and the cards under it. Call it before edit_card_story. A card named by its code (8.3b2) or in a link after # answers too. list_animations finds the story; a concept card that is one page has no story and is read with read_site_file.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "animation": ["type": "string", "description": "The story's animation_id from list_animations, or its link."],
                        "card": ["type": "string", "description": "Optional. One card of it: its id or its code."],
                        "depth": ["type": "integer", "description": "Optional. How many levels of the outline to list (0 = the top row alone). Omit for all of it; a book is hundreds of cards."],
                    ],
                    "required": ["animation"],
                ]
            ),
            MCPToolDef(
                name: "edit_card_story",
                description: "Change a story made of cards: a card's words, title, picture or source, new cards, cards and rows moved, renamed or removed, and the story's own title, colour and sources; as many changes as the learner asked for. They are made in order and all together: if one can not be made, none is, and the answer says which. Read it with get_card_story first. Keep a card to one picture and texts of one sentence or a small paragraph each (at most 40 words), with a plain title that says what the card explains. A card is a slide: \(Prompts.oneSlideRule) In a story that is a card in a row under it. A new drawing is a new entry in one of the story's drawings scripts, drawn as a slide (white, 16:9, no title in it) as save_animation describes, unless the story's other drawings are in the older 400 by 260 size: add it with edit_site_file first, then name it here. When the learner has not said exactly what goes where, call it with preview true and show them the outline. Returns what each change did; restore_site_version undoes it.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "animation": ["type": "string", "description": "The story's animation_id from list_animations, or its link."],
                        "changes": [
                            "type": "array",
                            "description": "The changes, first to last. A later one sees what an earlier one did.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "action": ["type": "string", "enum": ["change_card", "add_cards", "move_cards", "remove_cards", "add_row", "change_row", "remove_row", "change_story"], "description": "change_card changes the card id with set. add_cards puts new cards in row, or after a card. move_cards moves the cards ids, with all under them, to row, or after a card. remove_cards removes the cards ids and all under them. add_row opens a new row of cards under a card. change_row renames the row id, or moves it under another card or after another row. remove_row removes the row id with its cards. change_story changes the story's own fields with set."],
                                    "id": ["type": "string", "description": "change_card: the card. change_row and remove_row: the row."],
                                    "ids": ["type": "array", "items": ["type": "string"], "description": "move_cards and remove_cards: the cards, in the order they should stand."],
                                    "set": ["type": "object", "description": "change_card: any of title, label (the short name under a card of the top row), detail (a line under its title), heading (the section it stands under), words (its texts, first to last), drawing (a drawing's name) or image (a picture file of the card), views and marks (for an image: the [x, y, width, height] shown, and the one ringed or null, for each text), source (key?page=3, ?figure=1c or ?q=words, the key one of the story's sources), links ([{title, url}]), added (true for what is not from the story's source), question (asks for the card in the quiz). change_story: any of title, ground (#rrggbb), note, intro (the quiz's first question), chapters, sources ({key: {id, name}}), drawings, codes. null takes a field away."],
                                    "cards": ["type": "array", "items": ["type": "object"], "description": "add_cards: the new cards, each with the fields of set and optionally an id and rows ([{name, cards}])."],
                                    "row": ["description": "add_cards and move_cards: the row's id, or top for the top row. add_row: the new row, {name, cards}."],
                                    "under": ["type": "string", "description": "add_row and change_row: the card the row opens under."],
                                    "after": ["type": "string", "description": "The card (for cards) or row (for rows) to stand after. Omitted, they go last."],
                                    "first": ["type": "boolean", "description": "true puts them first."],
                                    "name": ["type": "string", "description": "change_row: the row's new name."],
                                ],
                                "required": ["action"],
                            ],
                        ],
                        "preview": ["type": "boolean", "description": "Optional, default false. true checks the changes and shows what would come of them; nothing is changed."],
                        "note": ["type": "string", "description": "Optional. What the learner asked for, in their words: kept with their feedback on visual explainers."],
                    ],
                    "required": ["animation", "changes"],
                ]
            ),
            MCPToolDef(
                name: "list_source_artifacts",
                description: "The artifacts a source is linked to — the app's Linked in menu on a source. For a paper, an article, a chapter, a video or a meeting, lists every Doc, site and animation linked to it and how: grounded (the record's own source links name it — an animation's sources, a site's cards, a Doc's grounding, a book standing for its chapters) or cited (a Doc's body holds a reference to it — its DOI or page address, or a foreverlm://source link), both when both. Each entry carries the record fields list_docs reports plus artifact_id, linked_by and url. Nothing is inferred from wording: a Doc that discusses a paper without linking it is not listed. Use it to answer \"where have I used this paper?\" before writing about it again.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The source: its id from list_sources or search_sources_semantic (or a unique prefix), a foreverlm://source/<id> link, or a web address the library holds."],
                    ],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_animation",
                description: "Remove an animation saved with save_animation from the library, with its files. Confirm with the learner first; this cannot be undone except by saving the files again. Refused for a Site — delete_doc removes those.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "animation": ["type": "string", "description": "The animation's animation_id from save_animation or list_animations."],
                    ],
                    "required": ["animation"],
                ]
            ),
            MCPToolDef(
                name: "read_notebook_markdown_file",
                description: "Read one complete .md or .markdown file from a Notebook workspace. Returns its Markdown and SHA-256 revision; pass that revision to write_notebook_markdown_file before replacing the file.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "path": ["type": "string", "description": "Relative path from list_notebook_files, for example Article draft.md or Drafts/Article.md."],
                    ],
                    "required": ["notebook_id", "path"],
                ]
            ),
            MCPToolDef(
                name: "write_notebook_markdown_file",
                description: "Create or replace a Markdown artifact in a Notebook's Other files workspace. To create a new file, omit expected_revision. To edit an existing file, first call read_notebook_markdown_file and pass its exact revision; a stale or missing revision fails instead of overwriting newer work.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "path": ["type": "string", "description": "Relative .md or .markdown path inside the Notebook."],
                        "markdown": ["type": "string", "description": "Complete Markdown file content."],
                        "expected_revision": ["type": "string", "description": "Exact SHA-256 revision returned by read_notebook_markdown_file. Required when the path already exists; omit only when creating."],
                    ],
                    "required": ["notebook_id", "path", "markdown"],
                ]
            ),
            MCPToolDef(
                name: "update_notebook_notes",
                description: "Replace a Notebook's synthesis notes (markdown) — the accumulated record of what the learner understands. Use append_notebook_notes to add without replacing.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "markdown": ["type": "string", "description": "Notes markdown."],
                    ],
                    "required": ["notebook_id", "markdown"],
                ]
            ),
            MCPToolDef(
                name: "append_notebook_notes",
                description: "Append markdown to a Notebook's synthesis notes without replacing existing notes.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "markdown": ["type": "string", "description": "Notes markdown to append."],
                    ],
                    "required": ["notebook_id", "markdown"],
                ]
            ),
            MCPToolDef(
                name: "split_notebook",
                description: "Split a Notebook into focused child notebooks by moving sources (and linked open questions) out of the parent pool. Each source moves to exactly one child — sources are not copied. The children are in the parent's library: a team's Notebook splits into that team. Use when a broad research thread naturally breaks into subfields.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "splits": [
                            "type": "array",
                            "description": "Child notebooks to create. Each entry needs title and source_ids; gap_ids is optional.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "title": ["type": "string", "description": "Child notebook title."],
                                    "topic": ["type": "string", "description": "Optional discovery topic. Defaults to title."],
                                    "source_ids": ["type": "array", "items": ["type": "string"], "description": "Sources to move into this child."],
                                    "gap_ids": ["type": "array", "items": ["type": "string"], "description": "Optional open-question IDs to move. Gaps linked to moved sources move automatically."],
                                ],
                                "required": ["title", "source_ids"],
                            ],
                        ],
                        "keep_parent": ["type": "boolean", "description": "Keep the parent notebook with remaining sources. Defaults to true. When false and the parent has no sources left after the split, everything else it holds (chats, Goals, tasks, Docs, courses, open questions, files) moves to the child that took the most sources and the parent is deleted."],
                    ],
                    "required": ["notebook_id", "splits"],
                ]
            ),
            MCPToolDef(
                name: "merge_notebooks",
                description: "Merge multiple Notebooks into one. The first notebook_id is the survivor; the others are folded in and deleted. Everything follows: source pools are unioned (deduped), and the merged Notebooks' chats, nested Goals, tasks, Docs, courses, scheduled tasks, Schedule placements, memory items, related-Notebook links, Ideas' links, Directions and workspace files move to the survivor. Open questions are deduped by summary, research questions unioned, and synthesis notes concatenated by default. All Notebooks must be in the same library (My Library or one team).",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_ids": ["type": "array", "items": ["type": "string"], "description": "At least two notebook IDs. The first is the survivor."],
                        "title": ["type": "string", "description": "Optional new title for the merged notebook."],
                        "merge_notes": ["type": "boolean", "description": "Concatenate synthesis notes from merged notebooks. Defaults to true."],
                    ],
                    "required": ["notebook_ids"],
                ]
            ),
            MCPToolDef(
                name: "list_open_questions",
                description: "List an explicitly identified Notebook's open questions (research gaps) — the emergent spine of what the learner is chasing.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "include_resolved": ["type": "boolean", "description": "Include resolved questions. Defaults to false."],
                        "status": ["type": "string", "enum": ["open", "improving", "resolved"], "description": "Optional status filter"],
                    ],
                    "required": ["notebook_id"],
                ]
            ),
            MCPToolDef(
                name: "create_open_question",
                description: "Create an open question on a Notebook: a research gap the learner is chasing, with no deadline. It is NOT a Goal and never appears in Plan. When the learner says \"goal\" in any form (\"set up a goal\", \"add this to my goals\", \"my goal is to understand X\"), use create_learning_goal instead — and if they named no deadline, propose one and confirm it rather than filing the goal here as a question. Questions also accumulate automatically from end_review_session after reviews.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "summary": ["type": "string", "description": "The question or thread the learner is pursuing"],
                        "source_id": ["type": "string", "description": "Optional source ID from this Notebook's pool to link the question"],
                        "severity": ["type": "number", "description": "Optional 0..1 priority or centrality"],
                        "status": ["type": "string", "enum": ["open", "improving", "resolved"], "description": "Defaults to open"],
                    ],
                    "required": ["notebook_id", "summary"],
                ]
            ),
            MCPToolDef(
                name: "update_open_question",
                description: "Update an existing open question on a Notebook (status, summary, linked source, severity).",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "Notebook ID from list_notebooks."],
                        "question_id": ["type": "string", "description": "Open question ID from list_open_questions"],
                        "summary": ["type": "string", "description": "New summary text"],
                        "source_id": ["type": "string", "description": "Link to a source in this Notebook's pool"],
                        "clear_source_link": ["type": "boolean", "description": "Remove the linked source"],
                        "severity": ["type": "number", "description": "0..1 priority or centrality"],
                        "status": ["type": "string", "enum": ["open", "improving", "resolved"], "description": "Question status"],
                    ],
                    "required": ["notebook_id", "question_id"],
                ]
            ),
        ]
    }
}
