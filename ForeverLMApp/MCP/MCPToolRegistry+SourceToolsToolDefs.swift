// MCPToolRegistry: the source tools tool definitions: each tool's name, description and schema.
import Foundation

extension MCPToolRegistry {

    static var sourceToolsToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "list_books",
                description: "Find books in My Library, including hidden books and archived chapters. Returns stable book_id, metadata, cover status and visible, hidden and archived counts. Use text to search book or chapter titles, authors, editions and categories. With book_id, source_id or include_chapters, also returns the chapters in order with source IDs, dates added, word counts and status. Before update_book, distinguish same-title books by ID and inspect suspect chapters with get_source_content.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "text": ["type": "string", "description": "Case-insensitive part of a name or other book detail."],
                        "book_id": ["type": "string", "description": "One exact book ID."],
                        "source_id": ["type": "string", "description": "A chapter's exact source ID."],
                        "include_chapters": ["type": "boolean", "description": "Include chapters for each match."],
                        "offset": ["type": "integer", "minimum": 0],
                        "limit": ["type": "integer", "minimum": 1, "maximum": 100, "description": "Books per page, default 30."],
                    ] as [String: Any],
                ]
            ),
            MCPToolDef(
                name: "update_book",
                description: "Edit one book in My Library by exact book_id from list_books. Omitted fields stay unchanged. An empty string clears an optional field. Set hidden for the entire active book. To bring back archived chapters, inspect them first, then set restore_archived true and hidden false. This preserves chapter IDs and reading history, without restoring schedule placements. To separate books filed together, pass split_source_ids and title. Only those chapters move to a new book and receive the other edits, even if the titles match. Returns the saved book and chapter states. No reimport or model call.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "book_id": ["type": "string", "description": "Exact stable ID, never a title lookup."],
                        "title": ["type": "string", "description": "Book title. Required when splitting."],
                        "author": ["type": "string", "description": "Author or list of authors."],
                        "subtitle": ["type": "string"],
                        "edition": ["type": "string"],
                        "kind": ["type": "string", "description": "Book category."],
                        "cover_image_id": ["type": "string", "description": "Use an existing image from list_images or save_image as the cover. Empty clears the cover. Choose only one cover field."],
                        "cover_source_id": ["type": "string", "description": "Use the original cover saved with this chapter's book file. Empty clears the cover."],
                        "hidden": ["type": "boolean", "description": "Hide or show the active chapters, including any restored now."],
                        "restore_archived": ["type": "boolean", "description": "Restore all archived chapters of the target book or split."],
                        "split_source_ids": ["type": "array", "items": ["type": "string"], "minItems": 1, "uniqueItems": true,
                                             "description": "A strict subset of this book's chapters to separate. Include only verified source IDs."],
                    ] as [String: Any],
                    "required": ["book_id"],
                    "additionalProperties": false,
                ]
            ),
            MCPToolDef(
                name: "move_source_type",
                description: "Change a source's type (e.g. reclassify an article as a paper).",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Source ID"],
                        "new_type": ["type": "string", "enum": ["article", "paper", "podcast", "book", "course", "video", "meeting", "manual", "unclassified"], "description": "Target source type"],
                    ],
                    "required": ["source_id", "new_type"],
                ]
            ),
            MCPToolDef(
                name: "remove_all_from_podcast",
                description: "Remove every episode of a podcast show (matched by show name) — dismiss + archive each, like Studio's 'Remove All from <show>'.",
                inputSchema: [
                    "type": "object",
                    "properties": ["show_name": ["type": "string", "description": "Podcast show name as shown in Studio"]],
                    "required": ["show_name"],
                ]
            ),
            MCPToolDef(
                name: "delete_review_session",
                description: "Delete a review session (or saved external session link) by ID.",
                inputSchema: [
                    "type": "object",
                    "properties": ["session_id": ["type": "string", "description": "Review session ID"]],
                    "required": ["session_id"],
                ]
            ),
            MCPToolDef(
                name: "update_review_session_sources",
                description: "Replace the set of sources linked to a review session. On a day's memory review (id memory-YYYY-MM-DD) a source left out of the set is removed from the day, as the × on its chip does: the tutor stops asking about it when the review is next opened, and a reopen on any device leaves it out.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "session_id": ["type": "string", "description": "Review session ID"],
                        "source_ids": ["type": "array", "items": ["type": "string"], "description": "Source IDs to link (replaces the current set)."],
                    ],
                    "required": ["session_id", "source_ids"],
                ]
            ),
            MCPToolDef(
                name: "update_review_session",
                description: "Rename a review session or chat, move it into a Notebook (file it under one), pin it, or hide it from the sidebar — what the chat's sidebar row offers. Omit a field to keep it; pass notebook_id \"\" to move the chat out of its Notebook into the ungrouped Chats list. Called from ForeverLM's own chat, leave session_id out to mean this chat: \"move this chat to my Bioelectricity notebook\" is notebook_id from list_notebooks and nothing else, and the chat then follows into the Notebook. Linked sources are changed with update_review_session_sources.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "session_id": ["type": "string", "description": "Review session ID from get_review_sessions. Required over MCP; omitted in ForeverLM's own chat it is the chat the call is made from."],
                        "title": ["type": "string", "description": "New title. Must not be empty."],
                        "notebook_id": ["type": "string", "description": "The Notebook (from list_notebooks) or the Goal (from list_goals) to file the chat under — a chat clearly about a Goal's sources belongs on that Goal, where its row and editor list it and its reviews read it as history; \"\" removes it from its Notebook or Goal."],
                        "is_hidden": ["type": "boolean", "description": "Optional: true hides the chat from the sidebar on every Mac signed into this account (the Hidden fold under Chats lists it again), false shows it. The chat, its transcript, its Notebook and its team copies are untouched, and search and get_review_sessions still find it; only the hide itself syncs."],
                        "is_pinned": ["type": "boolean", "description": "Optional: true pins the chat, as its row's Pin Chat does: Home's sidebar lists it under Pinned, newest pin first, on every device signed into this account; false unpins it. Only the pin syncs, never the chat's record; a day's memory review is never pinned. get_review_sessions marks pinned chats [pinned]."],
                    ],
                ]
            ),
            MCPToolDef(
                name: "extract_paper_metadata",
                description: "Run AI metadata extraction (author, journal, year, DOI) for an existing paper source.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Paper source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "extract_article_metadata",
                description: "Run AI title/author extraction for an article source.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Article source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "find_duplicate_papers",
                description: "Detect duplicate papers across the library with AI. Reports duplicate groups; if archive_duplicates is true, archives the lower-quality copy in each group and keeps the best.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "archive_duplicates": ["type": "boolean", "description": "If true, archive the lower-quality duplicates (default false = report only)."],
                    ],
                    "required": [],
                ]
            ),
            MCPToolDef(
                name: "find_podcast_match",
                description: "Search Apple Podcasts for an episode matching a source (by YouTube URL or title) and stage the match for confirmation.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "resolve_podcast_match",
                description: "Confirm or reject a podcast match staged by find_podcast_match. Confirm converts the source to a podcast episode; reject reverts it to queued.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Source ID with a pending podcast match"],
                        "confirm": ["type": "boolean", "description": "true to confirm, false to reject"],
                    ],
                    "required": ["source_id", "confirm"],
                ]
            ),
            MCPToolDef(
                name: "find_podcast_on_youtube",
                description: "Find the YouTube upload of a podcast episode whose transcript Apple Podcasts does not give: the Reader's Find on YouTube. ForeverLM reads the episode's own web page for the video it links, the show's YouTube channel (known from earlier episodes whose transcript came from YouTube) for uploads near the episode's release, and YouTube search, then ranks what it found with the learner's model, best match first; each candidate says where it was found (found_by). Nothing is attached. An upload is often titled differently from the episode, so show the learner the best match and, once they confirm it is this episode, call import_podcast_youtube_transcript with its url. always_for_show ticks the Reader's \"Always find <show> on YouTube\" for the episode's show, so its later episodes with no Apple transcript go straight to YouTube; false unticks it. Needs YouTube connected in Plugins › YouTube.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Podcast episode source ID."],
                        "always_for_show": ["type": "boolean", "description": "Optional. true ticks \"Always find <show> on YouTube\" for the episode's show, false unticks it; omit to leave it as it is."],
                    ],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "import_podcast_youtube_transcript",
                description: "Attach a YouTube video's captions to a podcast episode as its transcript: the Reader's Use Transcript, for a video the learner confirmed is this episode (from find_podcast_on_youtube, or a link they found themselves). The episode keeps its Apple Podcasts identity and records the video as where its transcript came from. It is readable as soon as the call answers; ForeverLM then formats the captions into paragraphs and removes ad reads with the learner's model in the background (the returned work_id; cancel_ai_work stops it and the raw captions stay). An episode that already has its transcript is refused unless replace is true.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Podcast episode source ID."],
                        "video": ["type": "string", "description": "The YouTube video: its address (youtube.com/watch?v=…, youtu.be/…) or its 11-character id."],
                        "replace": ["type": "boolean", "description": "Replace a transcript the episode already has. Defaults to false."],
                    ],
                    "required": ["source_id", "video"],
                ]
            ),
            MCPToolDef(
                name: "refetch_source_content",
                description: "Re-fetch a source's content from its URL and store it, clearing an error state. A web article is refreshed exactly as the app's Refresh from Website does it: read through ForeverLM's signed-in browser, cleaned, and stored with its re-archived page only when the site showed no bot check and returned at least as much text as the saved article, so a paywall preview never replaces it. A podcast episode's transcript is fetched again from Apple Podcasts the way the app fetches one, never its page's text, in the background: the answer names the work, cancel_ai_work stops it, and the stored transcript stays until the new one is saved. A YouTube video's or a Zoom recording's transcript is fetched again from the video, as fetch_video_transcript fetches one, never its page's text, and the stored transcript stays unless the fetch brings a new one. An X post and the thread above it are captured again; X's public copy holds only the first 280 characters of a long post, so the saved text stays when it holds more of a post than the new capture could read.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "import_local_pdf_as_paper",
                description: "Import a local PDF file from disk as a NEW paper source: it is copied into the synced Papers folder, its text extracted, and saved at once with its PDF; the Paper Metadata model then reads its title, authors, venue and year in the background, so the answer comes in seconds with the paper's id and a work_id (list_running_ai_work shows it while it runs; cancel_ai_work stops it and the paper keeps its PDF). Several imports can be sent together: each answers at once and their reading waits its turn. When the work is done the paper carries those fields; Source Content Cleanup then prepares its text, which can take several minutes more, and get_source_content returns it after that. A failure is saved on the paper, and extract_paper_metadata retries it. A paper the library already holds under the DOI printed in the PDF answers with its id instead, and one it holds without a PDF takes this one. To attach a PDF to an existing paper use attach_pdf_to_paper instead.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "file_path": ["type": "string", "description": "Absolute local path to a PDF file"],
                        "title": ["type": "string", "description": "Optional title override"],
                    ],
                    "required": ["file_path"],
                ]
            ),
            MCPToolDef(
                name: "import_local_file",
                description: "Import a file on this Mac into the library the way the app's own import of it does, whatever it is: a PDF as a paper (as import_local_pdf_as_paper does), as an article (a letter, essay or report kept as its PDF, as dropping it on the Articles tab does) or as a book, an EPUB or DRM-free Kindle file (azw, azw3, mobi, prc) as a book, a plain text or Markdown file (txt, md, markdown) as a text source. A paper is saved at once with its PDF and read by the models in the background, as import_local_pdf_as_paper does. A book goes through Add Book's importer: its title and author are read, it is split into chapters by the book chapter splitting model, and each chapter is filed under the book, with its cover. A paper or a book runs in the background, a few minutes for a long book, so the answer comes at once with a work_id (list_running_ai_work shows it, cancel_ai_work stops it); afterwards a paper carries its metadata, and for a book list_sources with source_type book, or search_sources_keyword for its title, lists the chapters. kind auto (the default) takes a PDF of 100 pages or more for a book and a shorter one for a paper; pass kind paper, article or book to choose. The file must be in the ForeverLM library or the Desktop, Documents or Downloads folder. A scanned PDF needs a text layer for its chapters to be found. title applies to a paper or an article: a book takes its title from the file, and a text source from its text.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "file_path": ["type": "string", "description": "Absolute local path to the file (a PDF, EPUB, Kindle, text or Markdown file)"],
                        "kind": [
                            "type": "string",
                            "enum": ["auto", "paper", "article", "book", "text"],
                            "description": "What to make of the file. auto (the default) chooses from the file: a PDF of 100 pages or more is a book, a shorter one a paper (pass article for a letter, essay or report in PDF); an EPUB or Kindle file is a book; a text or Markdown file is text.",
                        ],
                        "title": ["type": "string", "description": "Optional title override for a paper or an article"],
                    ],
                    "required": ["file_path"],
                ]
            ),
            MCPToolDef(
                name: "fetch_video_transcript",
                description: "Fetch and store the transcript for a YouTube video source, a one-off Zoom cloud-recording link (zoom.us/rec/play or /rec/share), or a Teachable lecture. YouTube: also extracts representative slide screenshots from storyboards when available. Zoom: prefers the recording's own transcript/captions and falls back to managed OpenAI transcription; passcode-protected recordings fail with a passcode request — ask the user for the passcode and retry with the passcode argument. An accepted Zoom passcode is saved securely in Keychain and reused for that source. Teachable: the lecture's audio is downloaded and transcribed in the background, a few minutes per lecture; the call returns at once and a later call (or get_source_content) returns the transcript — the learner must be signed in to the school inside ForeverLM. A transcript already stored is answered with as it is; refetch_source_content fetches it again from the video. Errors are surfaced directly when a transcript is unavailable.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Video source ID"],
                        "passcode": ["type": "string", "description": "Passcode for a protected Zoom recording (only needed when a previous call reported one is required)"],
                    ],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "list_video_cited_papers",
                description: "List the source candidates recorded for a source: papers found on a video's slides, papers explicitly mentioned in a meeting's transcript and notes, papers a paper's reference list cites, or — for a web article — the sources its links point at (other articles, papers, videos, podcasts; see scan_article_for_linked_sources). Each candidate carries a kind (paper, article, video, podcast, xPost), a url, and a status: 'pending' can be imported, 'unresolved' was observed but no matching record was found (dismiss only), 'imported' is already in the library (see imported_source_id), 'dismissed' was waved off and can be restored. A linked source also carries context: one line on what the article says about it. Use scan_video_for_cited_papers for videos, scan_meeting_for_mentioned_papers for meetings, scan_article_for_linked_sources for articles.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Video, meeting, paper or article source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "import_video_cited_paper",
                description: "Import one candidate from list_video_cited_papers into the library, through the pipeline its kind takes: a paper through the paper path (deduplication, metadata enrichment, PDF download), a video with its transcript, an article with its archived page. The candidate is then marked imported and linked to the source it produced. Requires a candidate with a url; unresolved candidates fail with an explanation and already-imported candidates are reported rather than imported again. Import only the candidates the learner asked for.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "cited_paper_id": ["type": "string", "description": "Candidate ID from list_video_cited_papers or scan_article_for_linked_sources"],
                    ],
                    "required": ["cited_paper_id"],
                ]
            ),
            MCPToolDef(
                name: "update_video_cited_paper_status",
                description: "Dismiss a candidate from list_video_cited_papers, or restore one that was dismissed. Pass status 'dismissed' to wave a candidate off, or 'pending' to put it back in play (a candidate with neither a DOI nor a url is restored as 'unresolved'). An imported candidate cannot be changed here — remove its library source instead.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "cited_paper_id": ["type": "string", "description": "Candidate ID from list_video_cited_papers"],
                        "status": ["type": "string", "enum": ["dismissed", "pending"], "description": "'dismissed' to wave the candidate off, 'pending' to restore a dismissed one"],
                    ],
                    "required": ["cited_paper_id", "status"],
                ]
            ),
            MCPToolDef(
                name: "extract_video_slides",
                description: "Capture a library video's slide frames so they can be shown and read, without reading them for cited papers. ForeverLM on the Mac takes a talk's slides by itself after its transcript arrives, or when the video is opened, and skips a video that shows none; call this when they are not there yet, or for a video it skipped (it downloads storyboards and streams parts of the video, so it takes longer on a long talk). Idempotent — a video that already has frames just reports how many. Makes no model calls, except to free models with write_points. Follow with scan_video_for_cited_papers to read the captured slides for the papers they cite. Pass cuts to cut the slides of a captured video out by eye, when a frame shows a room, a speaker or a webcam around the slide: look at the frames with show_source_image (whole true with sheet, then with slide), and name for each range of slides its corners, or that the whole frame is the slide, or that it shows no slide. Slides not named stay as they are; the whole frames are kept, so a cut can be corrected. A slide that builds up step by step is one slide, its last step: ForeverLM sees to that by itself, and join_steps, or one_slide in cuts, does it where it was missed. Pass retake when slides captured before 2027 lack what the speaker added last: their pictures are taken again near the end of each slide's time on screen. Pass points to write what was said in the talk as nested points, which the slides then show in place of the raw transcript; for a captured video the answer without cuts or points holds the points it has.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Video source ID"],
                        "find_slides": ["type": "boolean", "description": "Find the slide in every frame of a captured video that cuts does not name, and cut it out. A first go, which can be wrong: look at the deck afterwards (show_source_image with sheet) and correct it with cuts."],
                        "points": ["type": "string", "description": "What was said in the whole talk, as nested points in the order of the talk; replaces the points it has, and an empty text takes them away. A line each: \"[75-88] A point\", with its start and end in seconds, then \"- what supports it\", and two spaces more for each level deeper. Keep all the content and every number, in fewer words, without fillers; start a new point where the slide changes. The transcript itself is not changed."],
                        "write_points": ["type": "boolean", "description": "Have OpenRouter's free models write the points of a captured YouTube talk, next in line. Answers at once with how far it is; call it again to see more, a talk takes some minutes. Costs nothing. The setting talks.write_points does it for every talk by itself."],
                        "join_steps": ["type": "boolean", "description": "Find the slides of a captured video that build up step by step, and keep only the last step of each, on screen as long as all its steps were."],
                        "retake": ["type": "boolean", "description": "Take the pictures of a captured YouTube talk again, each just before its slide leaves the screen, and keep those that show more. Slide numbers, cuts, hidden slides, links and quiz schedules stay. A slide whose new picture lacks something keeps the one it has. Streams parts of the video, so it takes up to some minutes."],
                        "cuts": [
                            "type": "array",
                            "description": "Cut a captured deck: one entry a camera shot.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "slides": ["type": "string", "description": "Slide numbers, such as 1-14,17."],
                                    "corners": ["type": "array", "items": ["type": "number"], "description": "Where the slide's corners are, as 8 fractions of the frame from its top left: x, y of the top left, top right, bottom right and bottom left corner. The slide is squared up."] as [String: Any],
                                    "whole": ["type": "boolean", "description": "The whole frame is the slide; also takes a cut back."],
                                    "no_slide": ["type": "boolean", "description": "These frames show only people, a room or a title of the event: leave them out."],
                                    "one_slide": ["type": "boolean", "description": "These are the steps of one slide that builds up: keep the last one. A step named again with whole or corners is a slide of its own again."],
                                ] as [String: Any],
                                "required": ["slides"],
                            ] as [String: Any],
                        ] as [String: Any],
                    ] as [String: Any],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "scan_video_for_cited_papers",
                description: "Read a library video's distinct captured slides for the papers they cite, and record what is found. Works on any YouTube video with a transcript: if it has no captured slide frames yet, they are captured first (this downloads storyboards and streams the video for frames, so it takes noticeably longer on the first pass) — or capture them beforehand with extract_video_slides. Neither capture nor scan runs automatically. Independent slides are read concurrently. The default scan is spend-bounded to 40 slides and reports any skipped slides; pass all_slides true to read the complete captured deck and fully resolve its citations. By default a video that already has candidates is NOT rescanned, because that would put back papers already imported or dismissed; pass force to re-extract the slides with current detection and merge, keeping every existing decision and adding only genuinely new papers.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Video source ID"],
                        "force": ["type": "boolean", "description": "Rescan a video that already has candidates and merge the results, preserving existing statuses. Defaults to false."],
                        "all_slides": ["type": "boolean", "description": "Read every distinct captured slide and fully resolve its citations. Defaults to false, which reads at most 40 slides and reports how many were skipped."],
                    ],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "scan_article_for_linked_sources",
                description: "Read a web article's saved page for the sources its links point at — other articles and essays, papers, videos, podcast episodes, the author's earlier posts — and record each as a candidate the learner can add. This is how \"find all the linked sources\" is answered: call it with the article's source_id, show the learner the returned candidates (title, kind, site, context — what the article says about each), and import only the ones they pick with import_video_cited_paper. The links are read off the page deterministically; a model judges which of them the article uses as sources and describes each, and never invents or rewrites an address. Page plumbing (subscribe, share, profiles, tag pages, image files) is left out. An article with no saved page is fetched and archived first. By default an article that already has candidates is NOT rescanned — that would put back sources already imported or dismissed — and the existing candidates are returned; pass force to read the links again and merge, keeping every existing decision and adding only genuinely new sources.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Article source ID"],
                        "force": ["type": "boolean", "description": "Rescan an article that already has candidates and merge the results, preserving existing statuses. Defaults to false."],
                    ],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "make_article_reading_view",
                description: "Change how the learner reads one web article, in their own words, without changing the article: \"remove the inline citations\", \"hide the subscribe bar\", \"leave out the footnote numbers\". A model reads the article and names the exact pieces of its text to hide; the Reader then hides them on the page and the learner can switch back to the original any time. The article's saved page, its text, highlights, chat and search are untouched — only the Reader changes, and only on this Mac. Replaces the article's earlier reading view. Pass the learner's wish as the instruction, in plain words. If the model finds nothing matching the instruction, nothing is saved and the existing reading view stays. Answers with how many pieces are hidden and a few examples; tell the learner to open the article in the Reader, and show them what was hidden if they ask.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Article source ID"],
                        "instruction": ["type": "string", "description": "How the learner wants to read it, in their own words, for example 'Remove all inline citations like (Lewontin 1970)'"],
                    ],
                    "required": ["source_id", "instruction"],
                ]
            ),
            MCPToolDef(
                name: "get_article_reading_view",
                description: "Read an article's reading view: whether the learner has one, the instruction it was made from, whether the Reader currently shows it or the original, how many pieces of text it hides, and the first pieces as examples.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Article source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "set_article_reading_view_shown",
                description: "Switch an open or future Reader between the learner's reading view of an article and the original page. The reading view is kept either way, so switching back costs nothing.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Article source ID"],
                        "shown": ["type": "boolean", "description": "true to read the reading view, false to read the original"],
                    ],
                    "required": ["source_id", "shown"],
                ]
            ),
            MCPToolDef(
                name: "clear_article_reading_view",
                description: "Delete an article's reading view, so the Reader shows the original page and the list of hidden pieces is gone. Make a new one with make_article_reading_view.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Article source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "scan_meeting_for_mentioned_papers",
                description: "Read a meeting source's complete stored transcript and notes for academic papers participants explicitly mention, resolve each candidate against scholarly records, and save the results for import or dismissal. A recording-only meeting is transcribed on-device first. By default a meeting with existing candidates is not rescanned; pass force to scan again and merge genuinely new candidates while preserving every prior decision. Fails when the meeting has no readable material or recording.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Meeting source ID"],
                        "force": ["type": "boolean", "description": "Rescan and merge while preserving existing statuses. Defaults to false."],
                    ],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "fetch_source_from_archive",
                description: "Fetch article text from archive.ph for a paywalled or errored web source and store it as source content.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "Article source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "clear_source_derived_data",
                description: "Clear cached source text and embeddings without archiving or deleting the source.",
                inputSchema: [
                    "type": "object",
                    "properties": ["source_id": ["type": "string", "description": "The source ID"]],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "set_source_read",
                description: "Mark a source read or unread — the reader's Mark as Read. Web articles, papers and videos track a read state; other source types are refused. Marking read stamps now; marking unread clears the stamp. For a video, read means watched, as in the sidebar's Mark as Watched and Mark as Not Watched: false clears its watch progress and any read stamp on every device, true finishes a video that has played in the Reader (its length is needed) and is refused for one that never has. The Schedule's completion state is separate: set_source_completion.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "Source ID from list_sources."],
                        "read": ["type": "boolean", "description": "true to mark read (a video: watched), false to mark unread (a video: not watched). Defaults to true."],
                    ],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "update_source",
                description: "Update a source (title, author, type, paper venue/year/DOI, parent_group, content, paywall status). For book metadata including authors use list_books and update_book. A book source title is the chapter title.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The source ID to update"],
                        "title": ["type": "string", "description": "New title (optional)"],
                        "author": ["type": "string", "description": "New author (optional)"],
                        "source_type": ["type": "string", "enum": ["article", "paper", "podcast", "book", "course", "meeting", "video", "xPost", "manual", "unclassified"], "description": "New source type (optional)"],
                        "journal": ["type": "string", "description": "Paper venue/journal (optional)"],
                        "published_year": ["type": "string", "description": "Paper publication year (optional)"],
                        "doi": ["type": "string", "description": "Paper DOI (optional)"],
                        "is_paywalled": ["type": "boolean", "description": "Paywall status for article/paper/unclassified sources (optional)"],
                        "parent_group": ["type": "string", "description": "New course/book display title or stable group ID (optional)"],
                        "content": ["type": "string", "description": "New content text (optional)"],
                    ],
                    "required": ["source_id"],
                ]
            ),
        ]
    }
}
