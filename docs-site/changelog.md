# Changelog

All notable changes to ForeverLM are documented here. Dates are in YYYY-MM-DD format.

ForeverLM follows [semantic versioning](https://semver.org) against its public surface: the MCP tool contracts, the knowledge-base/sync format, and licensing compatibility. While the version is 0.x, minor releases may include breaking changes to that surface; patch releases never do.

## Unreleased

- **Typing in a slide no longer turns the page.** While you change the words on a slide, the space bar and every other key belong to those words: none goes to another slide, and none removes, copies or pastes one. **Return** starts a new line, and Backspace at the start of a line joins it to the one above; press **Esc** or click elsewhere when you are done. In a drawing, Return still ends the typing. **⌘C**, **⌘X**, **⌘V** and **⌘D** now also work after a click on the large slide, and **Full Screen** and **Duplicate** show the words you just typed. On the Mac.
- **A slide deck's tab goes to either half of a split window.** Drag it to the right half, or split it off from its menu. Two decks can now stand side by side in one window, each on its own slide, as can a deck and a list of the Space. Before, the Space and its decks stayed in the left half.
- **On the iPhone and iPad, a link to a slide opens the slide.** It said "Page Not Here", also when the slide was on the phone. It now opens the slide in its deck, so you can swipe on to the rest.
- **On the iPhone and iPad, a deck with speaker notes opens with them showing** under the slide.
- **The ForeverLM logo is on the opening screen of the iPhone and iPad app.** The screen shown while the app starts now names the logo itself instead of the app icon, which iOS may not draw there.
- **On the iPhone, buttons stay visible under a red screen filter.** With the red Color Filter some people read with at night, blue and green buttons went black on a dark screen. The player's controls are now white on dark and black on light, the app's blue is a pale blue in Dark Mode, and main buttons carry dark text on it. Marks for done, warnings and recording changed shade the same way.
- **Your decks of slides are on the iPhone and iPad.** **Slides** in the Space lists them. Open a deck for its slides in order, each under the one it goes deeper into, tap one, and swipe through the rest, one slide at a time and nothing over it. Turn the phone on its side for a larger one, or enlarge it with two fingers.
- **On the iPhone and in the car, the voice assistant talks on OpenAI's newest voice model, GPT-Live.** It listens while it speaks, looks things up in your library, canvases and slides while you go on talking, and on the iPhone what is said shows on screen as text. It has voices of its own to pick from. If your OpenAI key can't use GPT-Live, voice works as before. Conversations about one source, card reviews and the Mac keep the model they had.
- **On the iPhone, voice finishes its sentences.** On the phone's own speaker or in the car, the microphone took ForeverLM's own voice for yours and cut it off. It now waits while a reply plays, and **Interrupt** stops the reply when you want to talk. With headphones you still just talk over it. The voice screen shows a still symbol in place of the moving logo, and voice no longer asks you to open a canvas so it can look at it.
- **On the iPhone, a talk's transcript ends where the talk does.** A video whose slides were taken on the Mac showed the list of its picture files under the transcript, and Listen read it aloud.
- **A link to a page or concept card made this morning opens on the iPhone and iPad.** Tapped while the app was starting, a link to something new could say **Page Not Here** after 30 seconds, while the app was still syncing. The page is now fetched by itself, ahead of everything else, and the app says a page is missing only once it has looked. If iCloud can't be reached it says so, with **Try Again**.
- **On the iPhone and iPad, foreverlm.com links open in the app,** with no page in the browser in between.
- **An open concept card on the iPhone has no top bar, and you can say what should change right on it.** Going through your cards one by one now shows the card and nothing over it, on the card's own background, with a close button and one line at the bottom. Type what should change in that line, or tap its microphone and say it, and the card is redrawn in place on your chat model, with **Undo**. The lasso beside the line circles what to change, or draws a new card from a part. A card taller than the screen scrolls, and a changed card shows its new drawing at once, where it used to keep the old one until you opened it again.
- **Change and make concept cards on the iPhone.** Under an open card, say or type what should change and the card is redrawn in place: "make the arrow thicker", "this label should say triplet". Circle the part you mean first, from the lasso, if it is not the whole card. It is drawn on your chat model while you carry on, the rest of the card stays as it was, and **Undo** in the note that follows puts the card back. **New Concept Card** (the **+** in Concepts and on Home's Concepts tab, and in a source's **⋯** menu in the Reader) draws a card from what you say it should show, about the source you are reading or have Concepts narrowed to, and files it under Concepts.
- **The iPhone and iPad app uses less cellular data.** On 5G it now downloads only what you open, play, review or save offline, beside the small sync of the library itself. The text used for search, a space's **Download All Files** and audio fetched ahead wait for Wi-Fi, also when iOS is set to allow more data on 5G, which the app used to take for Wi-Fi. On Wi-Fi it brings in what you are likely to open next: your Schedule through tomorrow, what you read this week, recent Pages and concept cards, today's card pictures and audio you have started. That happens while the app is open, and in the background while the device charges.
- **Audiobooks on the iPhone keep going, faster, and several at a time.** Start **Generate Audiobook** on as many books as you like: they are made side by side, where a second book used to be refused until the first was done. On iOS 26 and later a book keeps generating while the phone is locked or you are in another app, with its progress on the Lock Screen; it used to stop within seconds. More of a chapter is made at once. After a lost connection a book carries on by itself as soon as the phone is back online, and says it is waiting for a connection only while it is. One box shows the progress (the Reader no longer adds a second one for the same chapter), and its new down arrow hides it while the books go on.
- **Review your cards by picture on the iPhone.** A card with a picture on its front now opens on it, large, with the question under it, where the picture used to be small and below the words. The review is always all of today's cards: the notebook picker at the top is gone, and a notebook's own Practice is still in its Studio. Tap any picture to see it full screen and pinch to zoom. **Show Answer** is now the large button at the bottom, where **Remembered** then appears, so you can go through a round with one thumb. The pictures of the whole round are fetched as it opens, so a weak signal does not hold up the next card.
- **Sets of concept cards are stories on the iPhone and iPad.** Concepts lists each set as one row under **Sets**, with the cards in no set below it, where every card used to be a row in one long list. Tap a set and swipe through it card by card, in the set's order. Under each picture are the sentence or two that says what it shows and the sources it explains; tap a source to open it in the Reader. The page after the last card offers **Quiz** and **Picture It First** on that set's cards, and **Quiz** is on every set's row too. Home's Concepts tab has a **Sets** shelf above the newest cards: each set with its first card as the cover. Search still finds a single card, and an open card that is in a set steps through the set ("3 of 14") and names its sources. Making and changing sets stays on the Mac, or with your assistant.
- **Concepts by source and in order, on the iPhone and iPad.** In Concepts, the filter button at the top narrows the cards to one paper, talk or chapter, picked from a searchable list of the sources that have cards. Its cards are numbered in the order they explain it, and **Review** goes through just those, in that order. With every card listed, a source's cards stay together and in order, on Home's Concepts tab too, and an order you chose on the Mac is the order on the phone.
- **On the iPhone and iPad, a concept card says what it shows and where it stands.** The sentence or two a card was saved with sits under its picture, on an open card and in One by One and Picture It First (after you reveal it); a quiz leaves it out. Under it, "2 of 4" with arrows steps to the card before and the card after about the same source.
- **Concepts have a tab of their own.** On the iPhone and iPad, Home has **Chat** and **Concepts** at the top, beside the menu button. Chat is the box to type in and its three suggestions, with nothing else on the page. Concepts is your newest concept cards as pictures, one across on a phone and a grid on an iPad, with **Review** (One by One, Picture It First, Quiz) and **See all…**; tap a picture to go through the cards from that one. The switch shows once you have a concept card. On the Mac, Home's chat no longer lists concepts under the box to type in: they are under **Concepts** in the sidebar, which opens them in their own tab.
- **The iPhone says it works with the Mac app.** The sign-in screen, the empty library (with a link to get ForeverLM for Mac), the Add Sources sheet and a source that has no text yet now say plainly that ForeverLM on your Mac adds your sources and prepares their text, and that they reach the phone through iCloud.
- **The iPhone opens straight to Home on a first launch.** The full-screen "Get started while iCloud syncs" page is gone: the library arrives in the background, and the sync line above the player on every screen says how far it is.
- **The iPhone asks which voice ForeverLM should speak in, once.** Before your first voice conversation, when no voice has been picked on any device, you choose one of the ten and tap **Start Talking**. It never asks in the car.
- **The iPhone asks who should read to you, once.** Before the first audio it has to make for someone who has never picked a voice or listened to anything, Listen (and Generate Audiobook) shows the model and voice to choose from, then carries on.
- **A sleep timer on the iPhone.** The full player has a moon beside the speed: pause after 5, 10, 15, 30, 45 or 60 minutes, or at the end of the chapter (or source) that is playing, in which case a book does not run on into its next chapter. The button shows the time left, and the place you had reached is kept.
- **On the iPhone, a whole audiobook in one tap.** A book's chapter list starts with **Generate Audiobook** (also under a touch and hold on **Listen** in the Reader): one price for every chapter that has no audio yet, then the chapters are made one after another, the ones after the chapter you are listening to first. A line above the player shows how far the book is, with **Stop**; a locked phone or a lost connection pauses it until you are back in the app. Before, each chapter had to be opened and started by hand.
- **On the iPhone, a book says where you stopped listening.** **Continue Listening** at the top of a book's chapters plays the chapter you were last in, from the second you left it.
- **The iPhone's player is one row, and no longer covers the Reader's buttons.** It showed four rows and sat on top of the Reader's bottom bar, so with something playing, **Listen** for the next chapter, **Voice** and **Ask** could not be reached. It is now the title, back 15 seconds, pause and close on one line, and it sits above the Reader's bar. Skipping ahead, scrubbing and the speed are in the full player, one tap on the title.
- **On the iPhone, longer audio comes in without a break.** While a narration is still being made, Listen plays what there is and takes in longer audio as it arrives. Each time, the sound used to drop out for a moment; now the longer audio starts in step with what you are hearing and takes over mid-word, at any speed. When you have paused, or the audio you have is about to run out, it is swapped in as before.
- **On the iPhone, a narration that is still being made no longer jumps back.** Listen plays the opening while the rest is generated and swaps in longer audio as it arrives; each swap now carries on from the second you are at, where it used to go back by as long as the swap took to prepare, twice that at 2x.
- **The iPhone says when your library is still arriving.** After a fresh install the Library listed whatever had synced so far with nothing to say more was on its way: 64 papers of a thousand, for the minutes the first sync takes. It now shows **Syncing your library** with a running count of sources on every screen, and a note under the Library's types that their counts are still growing. If iCloud stops answering part-way, it says the sync is paused and will be tried again.
- **On the iPhone, X posts are filed under X, with X's mark,** where the Library's row read "Xpost" beside a placeholder.
- **The iPhone names the voice model from the moment you ask for audio.** A paper's narration is prepared before the first chunk is generated, and the model's name now shows through that wait too.
- **CarPlay shows what voice is doing with a still symbol:** listening, thinking or speaking.
- **On the iPhone, a page shared on its own shows among your pages** and can be edited there when the share allows; sharing, Stop Sharing and Remove from My Library are on the Mac.
- **The iPhone opens on voice.** Home is ForeverLM's mark: tap it to talk about anything, name a source, or go through today's cards, which voice offers first when they are due; type instead whenever you can't talk (every voice conversation now has a field for that, so the gym is just voice). Everything else (notebooks, the library, To Read, Follow Up, Spaces, **Review Cards** to tap through them with their pictures, Memory and Settings) is in the menu at the bottom.
- **A daily quiz reminder on the iPhone,** on by default at 7:00 (or your review hour): tap it to go through today's cards, or use its Memory Check by Voice button. iOS asks once for permission.
- **The iPhone Reader's bottom bar fits the screen.** Its first and last buttons were cut off at the edges. Text size is now one button whose Smaller and Larger stay open while you tap them, and Share is in the ⋯ menu at the top.
- **The iPhone's Library is named Library and lists what you added last** under its types. In every list the titles start on one line whatever the source's type, and a row under a Papers or Articles heading no longer repeats the type.
- **A notebook's tab bar stays at the foot of the iPhone's screen.** On Sources the search field sat under it and pushed it up; the field is now at the top of the list.
- **On an iPad, Home's suggestions and composer sit in the middle** at a readable width instead of stretching across the screen.
- **The send button on a card's answer and a course quiz is the same dark disc as in chat** on the iPhone; it was the last blue one.
- **Links in a page on the iPhone are the app's blue**, not the web's old default.
- **iPhone Home follows the text size you set in iOS.** Its menu, suggestions and composer stayed one size under Larger Text.
- **iPhone Home in dark mode shows its edges:** the menu slides out from under a visible sheet, and the composer and round buttons are raised from the black. The composer grows up to five lines for a long question; Return starts a new line.

## 1.7.72 (build 472) — 2027-01-02

**Highlights:**
- **Add to Library only shows for papers you don't have yet,** also over a PDF on a lab's own site.
- **A paper in your library but not in the notebook you're in says Add to Notebook.**

- **Add to Library only shows for what your library doesn't have.** Over a PDF on a lab's own site, the Browser offered to add a paper you already had, though a click on a link to it opened your copy. The button, adding and clicking now all ask the same question. A PDF is also recognized by the DOI printed in it, when its address and file name say nothing. In a notebook's window, a paper that is in your library but not in that notebook now says **Add to Notebook**.

## 1.7.71 (build 471) — 2027-01-02

**Highlights:**
- **A source's right-click menu is short,** about a dozen items instead of 26. The rest is under **More**.
- **References keep being looked up after a busy day,** where ForeverLM used to give up on those papers.

- **A source's right-click menu is short.** It is down from 26 items to about a dozen, in the same order for papers, podcasts, books and videos. The rest is under **More**. On the Mac.
- **References keep being looked up after a busy day.** OpenAlex, one of the free catalogs, allows about a hundred searches a day. Once they were used up, ForeverLM kept asking and then gave up on those papers. It now asks PubMed first, waits for the next day, and then carries on. On the Mac.

## 1.7.70 (build 470) — 2027-01-02

**Highlights:**
- **Open as many tabs as you like, of every kind:** **+** always adds one, each on its own deck, page or paper.
- **Right-click a deck, canvas, page, course or source for Open in New Tab.**

- **Open as many tabs as you like, of every kind.** **+** now always adds a tab: a second deck of slides, page, paper, Library or Memory beside the one that is open, each named after what it shows. Right-click a deck, canvas, page, course or source for **Open in New Tab**. Back and a restart bring every tab back on its page. On the Mac.

## 1.7.69 (build 469) — 2027-01-02

**Highlights:**
- **A source on a slide opens your library's copy in the Reader,** also when the slide links to a PDF on another site.
- **PowerPoint and HTML exports have web links to the sources,** which you can click in PowerPoint.
- **Audio of an article saved twice plays again.**

- **A source on a slide opens your library's copy, also when the slide links to a PDF elsewhere.** Some slides link to a copy of a paper on a lab's own site. That address says no DOI, so it opened in the browser although the paper was in the library. The paper is now found by its title in the file's name, and opens in the Reader on the page the link names.
- **In PowerPoint and HTML exports, sources are web links.** A source that opens in ForeverLM's Reader becomes the paper's DOI, or the talk's video at its moment, for people who don't have ForeverLM. In PowerPoint the small source names and the papers printed on a slide can now be clicked; before, they were only part of the picture.
- **References that were left without an answer are looked up again.** One of the four free catalogs stopped working, and every reference the others did not know waited for it. Such a reference no longer waits, and the papers it happened to are searched once more.
- **A reference no longer links to an editorial that only shares its volume and page.** A record without authors is now taken only when the reference prints its title too.
- **Audio of an article saved twice plays again.** When two copies of an article became one, the audio made for the other copy no longer opened, and Listen on the iPhone could not get past it. It now plays. A paper that was given the audio of an article with the same address no longer shows that audio.

## 1.7.68 (build 468) — 2027-01-02

**Highlights:**
- **No paid web searches for a paper's references,** and papers already in your library are not searched again, until this is checked.

- **Looking for missing references on the web is off for now, and papers already in your library are not searched again.** Both came with 1.7.67. The web search could repeat itself at your cost, and the new matching has to be checked on real papers before it goes over a whole library. New papers are still matched against the free catalogs, by title and through PubMed too.

## 1.7.67 (build 467) — 2027-01-02

**Highlights:**
- **The iPhone plays the audio your Mac already made** instead of making it again, also for papers in a shared space. This needs the iPhone update too.
- **The card over a citation stays up** when you click between its numbers.
- **More references in a paper are clickable.** One the catalogs miss is searched again by title, then on the web.

- **The card over a citation stays up when you click between its numbers.** A click on the comma in "95,96" or the dash in "19–22", or from one number to the other, closed the card and opened it again. It now closes at a click elsewhere or Escape.
- **Listen on the iPhone finds the audio your Mac already made.** It now asks iCloud whether a source has audio before it makes any, and makes none when iCloud can't be reached. Audio the Mac makes for a paper that lives in a shared space now syncs, where it used to stay on that Mac; audio made earlier goes too, after the update. Members of the space can play it.
- **A liked Substack post you already saved from the Substack app is not added a second time.**
- **A paper's references get a link when a catalog search misses.** When a paper is added, an entry Crossref's whole-entry search left without a link is searched again by the title it prints, then by PubMed's citation matcher. A short title counts when the volume and first page agree, two eLife versions of one paper count as one, and a record with no authors is kept only when the volume and page agree. An entry the catalogs still cannot place is looked up with a web search: the search returns a DOI, Crossref confirms it against the other records that fit, and the link is kept only when the entry prints that record. A failed search is asked again. Papers already in the library are asked of the catalogs again after the update, and are not given a web search in bulk. **Find unlinked references with AI** in **Settings → Background → Papers** turns the model and the web search off.

## 1.7.66 (build 466) — 2027-01-02

**Highlights:**
- **A citation no longer replaces the paper you are reading.** Open and Add to Library open its paper in a new tab.
- **Listen is in the Reader's ⋯ menu, always,** and the buttons in the audio player line up.
- **Substack Notes are saved as the Note,** also when you are signed in to Substack.

- **A citation no longer replaces the paper you are reading.** **Add to Library** and **Open** on a citation now open its paper in a new tab, and your paper stays where you were in it. The same goes for papers cited in a highlight's note or a video.
- **The buttons in the Mac's audio player line up.** Sections, Settings and Stop stand on one line with the title, and speed, back, play, forward and the sleep timer are the same size and evenly spaced.
- **Listen is in the Reader's ⋯ menu, always.** Every source that can be read aloud has it there, on the Mac, with Pause and Stop while it plays. It was there only when the speaker at the bottom left was hidden. That speaker also no longer goes missing when the source you are reading moves to another pane.
- **Substack Notes are saved as the Note also when you are signed in to Substack.** Substack sends someone signed in a different page, and ForeverLM kept the feed around the Note from it. Notes saved that way before are read again.
- **Your Substack likes come in at once when your AI assistant names the profile,** not up to an hour later.

## 1.7.65 (build 465) — 2027-01-01

**Highlights:**
- **Back still works after an update or a restart.** The arrow leads to the paper you came from again.
- **Hide the text on any Library tab** and keep its icon: right-click the tab.
- **Your Substack likes can come in by themselves.** Right-click the Substack tab and choose Import My Likes….
- **The blue box around the open slide no longer covers its number.**
- **Substack episodes and subscriber-only posts no longer show an error.** They are kept as what their page shows.

- **Substack episodes and subscriber-only posts no longer show an error.** A podcast episode or paid post with almost no public text said "The page had no article text to read" in red. It is now kept with its title, its summary and the words its page shows, and a line saying the rest is for paid subscribers. The ones already in your library are read again by themselves.
- **Short Substack posts saved before 1.7.64 lose the feed around them.** Their title and author were corrected, but the old text stayed because the post itself is shorter. One you highlighted keeps its text.
- **Back still works after an update or a restart.** The arrow in the Reader goes back to the paper you came from, and the arrows at the top of the window to the places before, where they used to have forgotten both. Back from a link you followed inside a PDF is kept too.
- **Hide the text on any Library tab and keep its icon.** Right-click **Podcasts**, **Recent** or any other tab and choose **Hide Podcasts Text**; the name still shows when you point at it. The same menu brings it back.
- **Your Substack likes can come in by themselves.** On the Mac, right-click the **Substack** tab, choose **Import My Likes…** and type your profile's name: the articles and Notes it likes are added, from the last 30 days on, and new ones about once an hour while you use ForeverLM. It is off until you turn it on. Substack has no official way to do this and its terms don't allow automatic reading, so it can stop working.
- **The blue box around the open slide no longer covers its number** in a deck's list.

## 1.7.64 (build 464) — 2027-01-01

**Highlights:**
- **Substack has a place of its own** in the Library, beside X. Everything you saved from it moves there, newsletters on their own web address too.
- **Short Substack posts are saved whole,** with their author and without the feed around them.

- **Substack has a place of its own.** What you save from Substack is listed under **Substack** in the Library, on the Mac, iPhone and iPad, where it used to sit among the other articles. Everything already in your library moves there, newsletters on their own web address too, and so does whatever you save next. A short post (a Note) is saved as the post itself, with its author and its whole text, without the feed around it. Posts that had "Substack" for an author get the name of who wrote them.

## 1.7.63 (build 463) — 2027-01-01

**Highlights:**
- **Updates install while you use your Mac.** When you have been in another app for two minutes, ForeverLM restarts behind it and puts your windows back. Turn it off with Automatic updates in Settings.
- **The slides in a deck's list are numbered,** as in PowerPoint.
- **A source's title at the top of the Reader can be selected again.**

- **A source's title at the top of the Reader can be selected again.** Drag across it or double-click a word, then press ⌘C or add it to a chat. On macOS 27 a press on it did nothing, and the title said "Drag into a chat", which is what the small icon in front of it is for.
- **The slides in a deck's list are numbered,** as in PowerPoint. The numbers follow when you move, add or remove slides, and slides in a folded section still count.
- **Updates install while you use your Mac.** Once you have been in another app for two minutes, ForeverLM restarts behind it at a pause in your typing, and comes back with your windows as they were, without coming to the front. It still never restarts while you are in ForeverLM, while something plays, records or is being made, or while a window or text is open that it could not bring back. A window in full screen goes back into it when you return to ForeverLM. **Automatic updates** in Settings turns all of this off.

## 1.7.62 (build 462) — 2027-01-01

**Highlights:**
- **The card over a citation shows the whole reference, and only that one.**
- **Less work for your Mac** when it reads a canvas's slides for the search: each picture once, one at a time.

- **The card over a citation in a paper shows the whole reference, and only that one.** In some papers it began on the last line of the reference above and stopped before its own last line.
- **Slides on a canvas are read for its search once, and one at a time.** With the same canvas open in two windows, ForeverLM read each picture twice, which took more of your Mac than it had to.

## 1.7.61 (build 461) — 2027-01-01

**Highlights:**
- **Find a slide on a canvas by any word on it,** in pictures and speaker notes too. Press ⌘F, type, and press Return for the next one.
- **View in Library shows only for papers you can read there.** For others the button says Add PDF.

- **Search the words on a canvas's slides.** The find field at the top right of a canvas (**⌘F**) found a slide by its title only. It now also searches everything printed on the slides, pictures of slides too, their speaker notes and the names of their sources, inside folded stacks as well. Each result shows the slide, the line with your words and the region it is in. Press **Return** to go to the first one and again for the next, or use the arrows in the field. Pictures are read on your Mac, once, the first time you open the canvas; the list says while some are still being read.
- **View in Library shows only for papers you can read there.** On the page of a paper your library lists without its PDF, often because of a paywall, the button in Browser and the Reader now says **Add PDF** and lets you choose the file, or **Getting PDF…** while ForeverLM is still looking for it. Lists of cited papers say **PDF needed** there instead of **In library**.

## 1.7.60 (build 460) — 2027-01-01

**Highlights:**
- **The references popup stays open** while the pointer rests on the citation or on the popup.
- **Two windows no longer mix.** A highlight's card shows only in the window where you made it, and so do the side chat, the highlights list and the Clip tool.

- **The popup on a citation stays open while the pointer rests on it.** It could close by itself after a second or two. It now closes only when the pointer leaves both the citation and the popup.
- **What you do in one window stays in it.** With the same source open in two windows, the card of a highlight shows only where you made it. The side chat over a passage, the highlights list, the Clip tool, the filter of your chats and the sizes you drag beside slides belong to their own window too. Tabs and slides still go from one window to another, and a canvas still spreads over two displays.

## 1.7.59 (build 459) — 2027-01-01

**Highlights:**
- **Change the words on a slide** by double-clicking them, with ⌘Z to take it back.
- **Sections in a deck's list,** with headers that fold, as in PowerPoint. Decks you already have get theirs from their chapters.

- **Change the words on a slide by double-clicking them.** Type where they stand, then press **Return**, **Esc** or click elsewhere. **⌘Z** brings the old words back. A slide's title changes its name too. Words inside a picture, such as a page of a PDF, can't be changed this way, and ForeverLM says so.
- **A deck's list has sections, as in PowerPoint.** Each has a header with its name and number of slides; click it to fold the slides away or list them again. Decks you already have get theirs from their chapters, and a long deck opens as the list of them. Right-click a slide to add a section, or a header to rename, move or remove it. Drag slides onto a header to put them in that section.

## 1.7.58 (build 458) — 2027-01-01

**Highlights:**
- **Put your slides in order by dragging them** in a deck's list, several at once if you like, with ⌘Z to take it back.
- **Make a deck yourself** with New Deck, add slides from any deck or canvas, and copy, paste and duplicate them.
- **Show a deck full screen.**
- **Slides taken from a YouTube talk come with speaker notes:** what was said over each one.

- **Slides taken from a YouTube talk come with speaker notes.** When you put a talk's slides into a deck or on a canvas, each one starts with what the speaker said over it, under the talk's name and the time. Slides you took earlier get them too, where they had no notes. Notes you wrote are never changed, and meeting recordings are left out.
- **An assistant can write the speaker notes of many slides at once,** and leave those that have notes as they are.
- **Make a deck and fill it yourself.** **New Deck** in Slides makes an empty one. Right-click a slide, in a deck or on a canvas, for **Add to Deck**, or drag slides over from a deck in another pane or window.
- **Show a deck full screen.** The **Full Screen** button over a deck puts its slides on the whole display; the arrow keys, Space and a click go on, and Esc ends it.
- **Work on several slides at once.** ⌘-click or ⇧-click slides in a deck's list to move or remove them together.
- **Copy, paste and duplicate slides.** ⌘C, ⌘X, ⌘V and ⌘D work in a deck, from one deck to another, and to and from a canvas. ⌘Z takes each of them back.
- **Drag slides up and down a deck to reorder them.** In the list at the left of an open deck, drag a slide to where the blue line shows; the slides under it come along, and the list scrolls when you drag near its top or foot. Let go on the middle of another slide and it goes under that one. **⌘Z** takes a move back, also one made with Move Up or Move Down.

## 1.7.57 (build 457) — 2027-01-01

**Highlights:**
- **A slide always says its source in small grey letters, never cut off.** The book icon and its setting are gone.
- **Drag the line under a slide down as well as up,** over what was said in a talk and over speaker notes.
- **Notes, an index and the like no longer count as chapters of an audiobook.**

- **Drag the line under a slide down as well as up.** In the slides of a talk, the line over what was said stopped at the foot of the slide; it now goes on down, until one line of the words is left. The speaker notes in a deck and on a canvas have a line to drag too. Double-click it for the usual size.
- **A slide always says its source in small grey letters, never cut off.** The book icon and its setting are gone, also in the pictures a canvas draws slides from: a slide changes the first time you look at it up close. The letters are a little smaller, a talk goes by its speaker ("Picard 2024") and a long title by its first part. What does not fit on the line is behind "+1", and the list there shows each source whole.
- **Notes, an index and the like no longer count as chapters of an audiobook,** on the Mac, iPhone and iPad. A book with audio for all its real chapters now shows as complete, and **Generate Audiobook** and **Listen to Book** leave those parts out, as does listening on from chapter to chapter. Open one and press Listen to hear it.

## 1.7.56 (build 456) — 2027-01-01

**Highlights:**
- **A slide says where it came from in small grey letters,** such as "Shaulson et al. 2024", and one click opens the paper. Settings › Learning › Slides brings the icon back.
- **Every slide has its speaker notes in sight,** in its deck and, with the new note button, on a canvas.
- **A slide double-clicked on a canvas opens as a slide,** not as a web page.

- **A slide says where it came from in small grey letters.** Its sources stand in the bottom right corner as short links, such as "Shaulson et al. 2024", on the slides you already have too; one click opens the paper. More than three are behind "+1", which opens the list. **Settings › Learning › Slides** brings the icon back.
- **Every slide has its speaker notes in sight.** A slide in a deck now has the notes field under it from the start, also when it is still empty; the note button at the top hides it. On a canvas, the new note button among the tools, or **Show Speaker Notes** in a slide's right-click menu, shows the notes of the slide you select.
- **A slide double-clicked on a canvas opens as a slide,** in its deck or by itself, with its notes under it. It used to open as a web page in the Browser.

## 1.7.55 (build 455) — 2027-01-01

**Highlights:**
- **Slides take the place of Concepts everywhere.** Prof's morning and the daily review take their slides from your decks, and a link to an old set opens the slide it became.
- **A book shows its audio icon** as soon as one chapter has audio.

- **Audiobooks on the iPhone no longer stop with "Task Failed".** iOS ends a background task whose progress stands still for about half a minute, and one part of a chapter can take that long. The progress now keeps moving while a part is being made. When the speech service is busy or the connection drops, the book waits and tries again by itself, each time after a longer wait. A chapter the voice can't read, such as notes or references, no longer stops the chapters after it. If iOS closes the app, the book goes on from its finished parts the next time ForeverLM opens, or overnight while the phone charges on Wi-Fi.
- **Slides take the place of Concepts everywhere.** What were sets of cards are decks under **Slides**, on the Mac, the iPhone and the iPad, with their order, their deeper slides and their review dates. Links to an old set or card open the slide it became. Prof's morning and the daily review take their slides from your decks. An assistant that is asked for a set of cards makes a deck.
- **A book shows its audio icon as soon as one chapter has audio,** on the Mac, iPhone and iPad. It used to wait for every chapter, so an index or a notes chapter without audio kept it off a book you could listen to.

## 1.7.54 (build 454) — 2026-12-31

**Highlights:**
- **Press Delete to take the open slide out of its deck.** ⌘Z puts it back where it was, and the slide itself stays in your library.

- **Delete a slide from a deck with the Delete key.** On the Mac, press **Delete** and the open slide leaves its deck; **⌘Z** puts it back where it was, also after **Remove from Deck**. Slides under it stay and move up a level.

## 1.7.53 (build 453) — 2026-12-31

**Highlights:**
- **A talk's slides are followed to their end**, so what the speaker adds in the last seconds is on the picture too.
- **Slides taken earlier can be taken again.** Ask Claude, or any connected app, to retake the slides of a YouTube talk.

- **What a speaker adds to a slide last is caught too.** A chart or a label that was up for only a few seconds before the next slide could still be missing from the slide's picture. ForeverLM now follows each slide until it leaves the screen. This is for talks whose slides are taken from now on.
- **The slides of a talk you already have can be taken again, finished.** Ask Claude, or any app connected to ForeverLM, to retake the slides of a talk. Each picture that was taken halfway is replaced by one with everything the speaker added. The slides keep their numbers, their place in your decks and canvases, and their review dates. This is for YouTube talks, one at a time; nothing is replaced unless you ask.

## 1.7.52 (build 452) — 2026-12-31

**Highlights:**
- **A paper's tab dragged to the side keeps its paper.** It showed an empty reader before. A second chat or browser moved between panes keeps what it shows too.
- **The open slide has a blue ring** in a deck's list on the left.
- **A slide's sources are one short line each**, on the slides you already have too.
- **Show Transcript** is the new name of the button under a slide you are quizzed on.

- **The open slide stands out in a deck's list.** On the Mac, the small slide on the left that is open has a blue ring around it, as beside a talk's video.
- **A paper's tab dragged to the side keeps its paper.** A paper opened from a talk's slide stands in a tab beside the talk; dragged to the right for a side-by-side view, it showed an empty **Second reader**. It now shows the paper there, and so does **Split Right**. A second chat or a second browser moved between panes also keeps its conversation or its tabs.
- **Show Transcript in a quiz on slides.** The button that uncovers the words under a slide you are asked about says what it shows.
- **A slide's sources are one short line each.** The small window behind the Sources icon had a paragraph under every source. It now lists only the links, on the slides you already have too.

## 1.7.51 (build 451) — 2026-12-31

**Highlights:**
- **A talk's slides are taken when they are finished**, with everything the speaker added on them. This is for talks whose slides are taken from now on.
- **A chat waiting behind another tab survives every restart.**

- **A chat waiting behind another tab survives every restart.** Restarting twice without opening the Chat tab used to leave it empty.
- **A talk's slides are taken when they are finished.** The picture of a slide came from the middle of the time it was on screen, so a slide that fills up as the speaker talks could be stored half empty, with arrows that pointed at nothing. It now comes from just before the next slide, with everything on it. When a speaker comes back to a slide, the fuller of the two pictures is kept. This is for talks and recordings whose slides are taken from now on; the slides you already have stay as they are.

## 1.7.50 (build 450) — 2026-12-31

**Highlights:**
- **Larger words, and more room for them, under a talk's slide.** Drag the line between them, or press ⌘+ and ⌘−.
- **A paper you have opens in your library, wherever you click it.**
- **ForeverLM links open from Claude and ChatGPT**, also from the browser pane inside those apps.
- **Back undoes a jump inside a book**, and a minimized window stays minimized after a restart.
- **Web content filtering in the built-in browser.**

- **More room and larger letters for what was said under a slide.** Drag the line between a talk's slide and its words up or down to divide the space as you like; double-click it for the usual size. Two buttons above the slide, or **⌘+** and **⌘−**, make the words larger or smaller. Both stay that way for every talk.
- **Back undoes a jump inside a book.** Choose a chapter in Contents or go to a page, and Back returns to the line you were reading.
- **A minimized window stays minimized after a restart.** It used to come back open.
- **A paper you have opens in your library, wherever you click it.** A link to a paper on a slide, on a canvas, in a chat, in a Page or in another paper now asks your library first, at the moment you click. That finds papers you added after the link was made, and a preprint you saved of a paper that has since been published, which used to open in the browser. A paper marked as paywalled that has no PDF still opens on the publisher's page.
- **ForeverLM links open from a chat app's own browser pane.** A foreverlm.com link clicked in a chat app could stop at "Opening ForeverLM…", with a button that did nothing, because the pane inside the app opens no other apps. The page now asks ForeverLM on your Mac to open the link itself: decks and their cards, Pages, notebooks, sources and canvases.
- **Web content filtering in the built-in browser.** A site's name is looked up with Cloudflare's filtered DNS before its page is shown, searches run with the engine's strict setting, and a page the filter holds back says so.

## 1.7.49 (build 449) — 2026-12-31

**Highlights:**
- **ForeverLM opens where you were.** After an update or any restart, every window shows what it showed before, down to the slide or the line. This works from the next restart on.
- **Back shows what you saw before**: the same slide, scroll, zoom and find.
- **A talk's slides are easier to browse.** The small ones stand in a column beside the large one, with a clear ring on the one you are on; a slide that builds up is one slide; and a slide can fill the whole display.
- **What was said over a slide is easy to read**, as points, each under the slide it is about.
- **Add to Chat on any text you select**, also under a slide, on a card and on a web page.
- **ForeverLM says whether your day is on track**, and lists what to review today behind one button.

- **Back shows what you saw before.** Go back from a source and the one you left is as you left it: the same slide, scroll, zoom and find. The arrows at the top of the window do the same for places in the Space, courses, plugins, pages and canvases, and a link followed inside a paper or a book goes back to the line you came from. Scrolling on into a book's next chapter is no step of its own: Back leaves the book.
- **ForeverLM opens where you were.** After an update or any restart, every window shows what it showed before: the slide of a talk, the place in a paper, page, chat or list, the deck, the course, the canvas and the part of it you were looking at, and the panes beside it with their widths.
- **Add to Chat on any text you select.** On the Mac, words selected under a talk's slide, on a card, in a panel or on a web page now show **Add to Chat** beside them, as papers and chats already did. Under a slide, a selection can run over several points. From a slide, the chat is also told the talk, the slide and its time, and **Side chat** asks about the words on the spot. **⇧⌘K** does the same from the keyboard. On the iPhone and iPad, selected text in a PDF offers **Chat** beside Highlight.
- **A slide that builds up is one slide.** When a speaker adds to a slide step by step, a talk's slides now hold only the last step, with everything on it, for as long as all the steps were on screen. Talks already in your library are gone through by themselves while the Mac is plugged in. Quiz scores and links you had on a step move to the slide that stays.
- **The small slides stand beside the large one.** Browsing a talk's slides, the others are now in a column on the right, as beside the video, instead of a strip along the bottom, so the slide and what was said under it have more height. In a narrow pane they stay at the bottom. A thick coloured ring marks the slide you are on, here and beside the video.
- **A talk's slide can fill the whole display.** **Full Screen** above the slides, or a double-click on the slide, shows it with nothing around it. The arrow keys, Space or a click go to the next one, and Escape brings you back.
- **A talk's slides stand in one place.** With the slides beside the video, the transcript no longer shows them a second time; the papers they cite stay there. Turn the column off (**⋯ › Video**) and the slides are in the transcript again. Right-click a slide beside the video to find the papers on it.
- **A paper on a talk's slide opens in a new tab.** Clicking one used to put the paper in place of the slides. The talk now keeps its own tab, on the slide you were on.
- **What was said over a slide is easy to read.** Under a talk's slide you now read nested points: each thing the speaker said, with what supports it under it, instead of a wall of raw captions. ForeverLM has OpenRouter's free models write them, for the YouTube talks in your library and for each new one, once you turn on **Settings › Background › Talks › Write what was said as points**. It never uses a paid model. Each answer is checked against the transcript, so nothing said is left out, and when the day's free requests are used it goes on the next day. Free models may keep what they are sent, so meetings are never sent. Your assistant can write the points of a talk too (`extract_video_slides` with `points`). Until a talk has its points, its slides show whole sentences, one a line, without the uhs, ums and coughs, and no longer cut off at the start and end. Each sentence stands under one slide, the one it is about: a speaker often starts on the next slide just before showing it, and those words used to end up under the slide before. The transcript itself stays as it was said, and a quiz still compares with that.
- **ForeverLM says whether your day is on track.** The calendar button at the bottom left counts your own blocks and the sources put on today: "On track · 2 of 4 done". When a block of yours ends, ForeverLM asks once whether it got done, with **Done** and **Move to** the next free time. Turn it off in Settings › Learning › Day with **Ask if a planned block got done**.
- **Today's sources to review are in one list, with one button.** **To review today**, under the calendar button, lists what you or an assistant put on today; **Review** goes through what is left.
- **Review in ForeverLM, Claude or ChatGPT.** Choose the place beside **Review**, or under **Start Review** in Memory. Claude and ChatGPT open with the prompt filled in, and what you answer there is saved in ForeverLM.
- **A source you finished before can be planned again.** Put on today or a later day, it starts as not done; it used to show as already finished.

## 1.7.48 (build 448) — 2026-12-31

**Highlights:**
- **Claude stops only once a Claude limit is reached**, not when an answer might pass it.
- **In podcast transcripts, a passage stands under the person who says it.**
- **A canvas opens on its cards**, also when its stacks stand far apart.
- **A stack added beside a wide one moves clear by itself** instead of pushing the rest of the canvas away.

- **Claude stops only once a Claude limit is reached.** It was refused when the most an answer could cost didn't fit any more, which with a long chat was many dollars early. The answer that reaches the limit can now end somewhat above it.
- **A canvas opens on its cards.** When stacks stood too far apart to show whole, the canvas opened on the empty space between them, and **Back to Content** went there too. Both now go to where most cards are.
- **A stack added beside a wide one moves clear by itself.** It used to push everything on its right along, again with each stack added, until the rest of the canvas was far out of sight.
- **In podcast transcripts, a passage stands under the person who says it.** Older formatting could write a second name inside somebody's turn, so that part of a host's introduction or answer stood under the guest. Those episodes are corrected once after the update, from the audio's own speakers. Not a word of a transcript changes.

## 1.7.47 (build 447) — 2026-12-31

**Highlights:**
- **An open What's New no longer holds up the next update.**

- **On the Mac, an open What's New no longer holds up the next update.** After ForeverLM had updated by itself, the next update waited until you clicked **Continue**. It now installs, and What's New then also covers the versions before it that you have not read about, up to four in all. You can also quit ForeverLM while What's New is open.

## 1.7.46 (build 446) — 2026-12-31

**Highlights:**
- **Podcast speakers aren't given a name from another show.**
- **NEXT no longer stands in transcripts as if it were a speaker.**

- **Podcast speakers aren't given a name from another show.** Some episodes named the wrong person as host, because an example in the app's own instructions was taken for the answer. A name is now used only when something in the episode or its show bears it out, and one wrong name no longer spreads to a show's other episodes. **NEXT** no longer stands in transcripts as if it were a speaker.

## 1.7.45 (build 445) — 2026-12-31

**Highlights:**
- **Finding the papers on slides no longer freezes ForeverLM.**
- **Citations by name open in papers whose reference list is numbered.**
- **Less work after a start**, while waiting downloads are looked up.

- **Finding the papers on slides no longer stops ForeverLM.** For each paper found on a slide, the Mac app went through every address and book in your library, and drew an open reader again for each talk, which could freeze it for several seconds. It now looks each paper up once. It also knows more journals' short names, such as "NBT" and "Circ Res".
- **Citations by name open in papers whose reference list is numbered.** Where a paper wrote "Yang et al. 2021" but numbered its list, a click on the citation did nothing.

## 1.7.44 (build 444) — 2026-12-30

**Highlights:**
- **Slides you were quizzed on come back in the daily review**, as deep as the speaker went.
- **The papers on a talk's slides are found now**, without opening each slide.
- **Search by meaning takes half the memory.**

- **Search by meaning takes half the memory.** On the Mac, ForeverLM keeps the numbers it compares your library by in half the room, which saves about 600 MB in a large library. Changes an assistant makes to a large canvas are saved with less work too.
- **The papers on a talk's slides are found now.** On the Mac, the pictures of a talk's slides were never read by the pass that goes through your library, so its **Papers** list stayed empty unless you opened each slide. They are now read by themselves, for the talks you have while the Mac is plugged in. AI is then given only the slides whose words hint at a paper. More journals' short names are known too, such as "Nat Hum Behav" and "Endocr Rev", and starting the app no longer opens every slide again to look for papers.
- **Slides you were quizzed on come back in the daily review.** Each score in a chat quiz now sets when that slide returns in Memory's **Start Review** on the Mac, for a talk's slides as well as a deck's. There it asks the same thing: explain what the slide shows, as deep as the speaker went. The slides the talk rests on come back; one shown in passing, or one you had right that the talk does not rest on, stays away. Key slides of a talk you have begun are asked too, even if you did not get to them, and once you have explained half of those, so is the story of the slides together. It all stays within the slides your daily minutes hold, and a talk you have not begun is never brought up.

## 1.7.43 (build 443) — 2026-12-30

**Highlights:**
- **Be quizzed on slides in a chat, one slide at a time.** Say "quiz me on this deck".
- **Claude and other assistants can steer what ForeverLM shows:** open a deck at a slide, go to the next, play a talk from a moment.
- **Reviews of slides go as deep as the speaker did.**
- **Citations open in more papers.**
- **AI Usage lists only what is running**, with Stop on each task.

- **Claude, ChatGPT and other assistants can steer what ForeverLM shows on your Mac.** Say "open that deck at slide 5", "next slide", "play the talk from 12:34", "show me Figure 2 of that paper" or "go to that card on the canvas", and the window moves there. They can also see what is on screen: which deck and slide, which moment of a talk, which page or canvas, in each window. "Quiz me on this deck" works from there too, one slide at a time. ForeverLM no longer jumps to the front when an assistant opens something; ask it to bring ForeverLM forward if you want that. (`open_in_app`, `steer_app`, `open_quiz_slide`, `get_app_context`)
- **Citations open in more papers.** A paper whose reference list starts on the same line as the journal's short name (The Journal of Physiology) had no list, so its citations opened nothing. ForeverLM now finds that list, and reads the papers without one again by itself. Raised citation numbers also open in papers whose PDF doesn't say that they are raised.
- **AI Usage lists only what is running.** The **Stop a Background Task** menu under Running now is gone, and **Stop Everything** with it. **✕** on a row still stops that task until you resume it. Under **Activity**, a task that runs on its own and has no switch in Settings now has **Stop** on its line, and **Resume** once stopped. If you cleared a stopped task from the list, a line says it is still stopped, with **Show**.
- **Be quizzed on slides in a chat, one slide at a time.** On the Mac, say "quiz me on this deck" or "let's walk through each slide" in any chat, or choose **Slide by Slide in Chat** from **Explain** on a deck or a talk's slides. The chat opens each slide alone in your other window, or beside the chat if you have one window, and asks what it shows. Say it or type it. You get a score out of 10 with what you had and what was missing, held against what the speaker said, the papers printed on the slide and general knowledge, and the next slide opens by itself. What was said and the speaker notes stay hidden until you ask for them. Papers printed on a slide are found even if the video was never searched for them. On a deck, each score also decides when that slide comes back in Memory.
- **Reviews of slides go as deep as the speaker did.** A slide the speaker only passed over needs one sentence, and a slide they dwelt on gets the follow-up questions. Nothing is taken off for detail the speaker left out. This holds for the quiz in a chat and for **Explain**, **The Whole Story** included.

## 1.7.42 (build 442) — 2026-12-30

**Highlights:**
- **A paper's figures go on slides in one step.** Ask a chat for them in a deck.
- **AI reads every talk's slides for papers by itself**, on free models first.

- **AI reads every talk's slides for papers by itself.** Papers shown only by their title, or as a picture of their first page, now join a YouTube talk's **Papers** list too, for new talks and those you have. A free model from OpenRouter reads them, and Claude when that one can't answer and you set a monthly limit for Claude. Only slides that seem to show a paper are sent, each once, and a meeting's slides never are.
- **A paper's figures go on slides in one step.** Ask a chat for a paper's figures in a deck and all of them go in at once, in the paper's order, each cut sharply from the PDF, titled by its caption and with a link back to the figure. The chat used to open every figure one by one and had no way to put them on slides, so it could say it was adding them and save none. A slide a chat writes itself can now hold any picture from your library too.

## 1.7.41 (build 441) — 2026-12-30

**Highlights:**
- **Quiz yourself on the story of a deck.** Tell it aloud or in writing, and compare it with the talk.
- **The papers on slides you already have become links sooner.**
- **More papers have clickable citations:** where a PDF's list can't be read, the publisher's is used.
- **Full-screen windows survive an update that installed itself.**

- **Quiz yourself on the story of a deck.** On the Mac, a deck under **Slides** and the slides of a talk have an **Explain** button. **The Whole Story** fills the window with the slides, one large and the rest in a strip, and a page beside them. Press **Speak** and tell the story you think they tell: your words appear as you say them, a pause does not end it, and you can correct the text before you send it. You can also type. **Compare** gives you one question back about the weakest step. Your answer is held against what the speaker said over those slides, when the deck is linked to its talk or was taken from it, and against the papers printed on them. You see none of that before you answer. **Show the Story** then puts the story itself beside yours, and a slide's number in it brings up that slide. A long deck is told in parts, starting with the slide you are at. **This Slide** asks about one slide, and **Explain** on a canvas uses the talk and the papers too.
- **The papers on slides you already have become links sooner.** On the Mac, slides and talks that name a paper now go first, also on battery and with little room on the disk, and one paper that can't be looked up no longer holds up the rest. ForeverLM now asks Crossref, where it looks papers up, one question at a time, so fewer are refused, for reference lists too.
- **Papers whose reference list can't be read take the publisher's.** Some PDFs print their list in a way ForeverLM can't read, so no citation in them opened anything. For those it now takes the list the journal registered with Crossref, free and without AI, where that says which citation each entry belongs to. Papers left without a list are read again by themselves.
- **Full-screen windows survive an update that installed itself.** ForeverLM came back behind the locked screen, where macOS allows no full screen. It now waits until you unlock the Mac.

## 1.7.40 (build 440) — 2026-12-30

**Highlights:**
- **Papers printed on slides are links**, and every talk with slides lists its papers.
- **Speaker notes on slides**, which PowerPoint files carry too.
- **Export a deck of slides to PowerPoint or HTML.**
- **Podcast transcripts show who is talking**, by name.
- **More papers have clickable citations**, and they open sooner with less memory.
- **After an update, every full-screen window comes back in full screen.**

- **Speaker notes on slides.** The note button at the top of a deck shows a field under the slide for what you want to say with it. A slide keeps its notes in every deck and on every canvas, where they are in the details of a selected slide, and nothing is drawn on the slide itself. **Export ▸ PowerPoint…** puts them in PowerPoint's own speaker notes. Assistants can read and write them, and the iPhone shows them.
- **Papers printed on slides are links.** A line such as "Holt et al. Sci Adv 2019" on a slide has a thin line under it: click it to open the paper, in the Reader when it is in your library, else on the web. It works in decks, on canvases, on a talk's slides and on the iPhone. The Mac finds the papers when a slide comes in, and goes through the slides you already have by itself while it is plugged in. When it isn't sure which paper is meant, the line stays plain text.
- **Every talk with slides lists the papers on them by itself.** The papers printed on a talk's slides stand beside the slide in the transcript and in its **Papers** list, ready to open or add to your library, for new talks and those you already have. A deck of slides has a button at the top that lists its papers, each with its slide.
- **Podcast transcripts show who is talking.** On the Mac, the reader showed **Speaker 1** and **Speaker 2** even when the names were already stored. It now shows the names. Episodes whose names weren't found the first time are looked at again in the background, and your assistant can do the same for older ones. Someone who isn't clear stays a number.
- **Export a deck of slides to PowerPoint or HTML.** On the Mac, a deck's menu under **Slides** has **Export ▸ PowerPoint…** and **HTML Slides…**, as a canvas has. Right-click a slide in a deck to export only that one with the slides under it. The slides of talks and PDFs can be exported the same way.
- **More papers have clickable citations.** The reference lists of some journals could not be read: names set against their initials ("Smith,J."), entries that open "Smith J et al", and a **References** heading printed beside the journal's name. Papers left without a list are read again by themselves.
- **Papers open their citations sooner, with less memory.** How each number on a page is set is now read only in papers that cite with raised numbers. It took most of the time, and macOS kept several megabytes for every paper read that way.
- **After an update, every full-screen window comes back in full screen.** One could stay a large ordinary window when you clicked somewhere while ForeverLM was opening.

## 1.7.39 (build 439) — 2026-12-30

**Highlights:**
- **The Claude limits count only Claude**, no longer other models that ran on your own keys.
- **Whatever you drag to another window opens there:** a deck at its slide, a course, a canvas or a web page, and items from their lists too.

- **The Claude limits count only Claude.** They went by OpenRouter's total for all your own keys, so GPT answers and images used them up too. ForeverLM now adds up what each Claude call was charged, on your Mac and your iPhone.
- **Whatever you drag to another window opens there.** On the Mac, a tab dragged from one ForeverLM window to another shows what it showed: a deck at its slide, a course, a canvas, a web page, where it used to open the Space or the place's first page. Decks, single slides, canvases, lists, notebooks, courses, pictures, talks and PDFs of slides, pinned items and recent ones can now be dragged from their lists onto any pane or tab row, in the same window or another, as sources, chats and pages can. A chat still attaches what it can read, and a canvas still sets cards down. A card dragged off a canvas onto a window without one opens there and stays on its canvas.

## 1.7.38 (build 438) — 2026-12-30

**Highlights:**
- **The Effort slider can be dragged every time.** It followed the first drag and then stayed put until the menu was closed.
- **A book's deck of slides shows the book's cover.**
- **Slides can link to the talk they are from**, with a play button that opens it beside them.

- **The Effort slider can be dragged every time.** In the model menu it followed the first drag and then stayed where it was until the menu was closed.
- **A book's deck of slides shows the book's cover.** Under **Slides**, on the Mac and the iPhone, a deck with the title of a book in your library has that book's cover as its picture, where it showed its first slide.
- **Slides can link to the talk they are from.** Click a deck's name and choose **Link to Talk…**, then pick a talk, podcast or recording in your library or paste a web address. A play button at the top of the deck opens the talk beside the slides, on the iPhone too, and the talk's **⋯** menu opens its slides. Right-click one slide to give it a talk of its own. Assistants set the link with `talk` in `save_slide_deck` and `save_slides`.

## 1.7.37 (build 437) — 2026-12-30

**Highlights:**
- **Slides are in Spaces only:** the Library no longer has a Slides tab.
- **ForeverLM no longer stops for a moment when something syncs in.**
- **Updates install by themselves** also when assistants never stop.
- **New talks keep their black slides too.**

- **New talks keep their black slides too.** When a presenter stood on a black slide whose labels came back on later slides, that slide was still left out of the deck. It now stays.
- **Slides are in Spaces only.** The Library, which lists your sources, no longer has a **Slides** tab. The slides of your talks, recordings and PDFs are where your decks are, in the Space under **Slides**, in **Talks and PDFs**, and the search there finds them by what is written on them.
- **Updates install by themselves also when assistants never stop.** An assistant that kept calling ForeverLM held a waiting update back for as long as it went on. After ten minutes the Mac app now makes its own pause: it lets the calls that are running finish, asks new ones to come back in a few seconds, and restarts. As before, this happens only while nobody is at the Mac, and work that takes long, such as making a course, is waited for.
- **ForeverLM no longer stops for a moment when something syncs in.** Each change from iCloud had it read every canvas again before it could do anything else, which took more than a second with large canvases. It now reads only the canvas that changed, in the background.

## 1.7.36 (build 436) — 2026-12-30

**Highlights:**
- **New talks keep all their slides,** also with the presenter on them, and interviews keep none.
- **A paper you open gets its clickable citations right away.**
- **Chat finds a paper's PDF by itself.**

- **A paper you open gets its clickable citations right away.** A paper whose reference list had not been read yet waited for its turn behind the rest of the library, and its citations did nothing until then. Its list is now read as you open it, and papers without a list go first in the background.
- **Chat finds a paper's PDF by itself.** When a chat on the Mac needs the file of a paper in your library, to crop a page for a slide for example, it gets it from the library. It used to search your disk with a command you had to allow.
- **New talks keep all their slides, and interviews keep none.** Where the presenter stands on the slide itself, a slide that stayed on for several minutes could be taken for a room and left out. And a few moments of an interview could still be kept as slides.

## 1.7.35 (build 435) — 2026-12-30

**Highlights:**
- **Follow-ups in Chat go straight through,** and Chat reads them after the step it is on.
- **Prof's morning is slides:** what came in, a few to explain back, and one for a canvas.
- **Prof no longer drafts cards at night** unless you turn it on.

- **Follow-ups in Chat go straight through.** A message sent while Chat is still working shows in the conversation at once, as any sent message, where it used to wait in a line above the box with buttons to send, edit or delete it. Chat reads it as soon as the step it is on is done and carries on with it in mind, keeping what it had already found; if it is already writing its answer, yours comes right after. A command waiting for **Allow** no longer holds your message up: it doesn't run, and Chat reads what you wrote. **Stop** ends the reply and your message is answered next. On the iPhone, a message sent during a reply looks sent too, and is answered when the reply ends.
- **Prof's morning is slides.** Today's page in Prof shows what came into your library as slides, one a source with deeper slides under it, a few slides to explain back in your own words, and one new slide that could go beside one on a canvas of yours. **Start My Morning** takes you through the slides and then the explaining, or start either by itself. **Put on** your canvas sets the slide down beside the one it goes with, and **Undo** takes it back; **Not Now** leaves it, and nothing goes on a canvas by itself. The card counts are gone. The briefing, the overnight note and your conversation are under **Note and Chat**. The iPhone has the same page without the canvas part.
- **Prof no longer drafts cards at night** unless you turn on **Settings → Learning → Chat skills → Prof drafts cards at night**.
- **The model menu opens at the right height.** It could open a little too high above the chat box.

## 1.7.34 (build 434) — 2026-12-30

**Highlights:**
- **Slides takes the place of Concepts.** Your old concept cards are in decks under **Slides**.
- **Citations in papers open their reference,** also in PDFs that have no links of their own.
- **Set a model's effort with a slider,** in the model menu under the chat box.
- **Monthly limits on Claude,** in **AI Usage › Spending**.
- **Work without asking,** off until you turn it on in **Settings → Learning**.

- **Chat can work without asking.** Turn on **Work without asking** in **Settings → Learning**, and chats on this Mac change files and run commands without a card to click each time. It is off until you turn it on, and a chat can't turn it on for you.
- **Monthly limits on Claude.** In **AI Usage › Spending** you can set what Claude may cost a month on your own Anthropic keys, with the day each limit renews, such as $40 on the 1st and $40 on the 15th. ForeverLM reads the cost from OpenRouter, counting your Mac and iPhone and fast mode's higher price, and doesn't send an answer that could pass a limit. It says so, and charges no other key or model instead. If OpenRouter ever pays for Claude with its own credits, Claude pauses until you say otherwise.
- **ForeverLM works less while assistants save a lot.** Every save had it read your whole library again, once for each open window, count every card and compare every paper with every other. A run of saves is now read every few seconds instead, and the first change still shows at once.
- **Every citation in a paper opens its reference.** Many PDFs, author manuscripts and older papers above all, have no links on their citations, and only ones like "[26]" were made clickable. Now "(Yang et al., 2021)", "(26)" and a small raised 26 are too, in the papers you already have and in every one you add: point at one, or click it, to see the reference, with **Open** or **Add to Library**. An assistant can look for papers whose citations still open nothing with `check_paper_citations`.
- **Set a model's effort with a slider.** On the Mac, the model menu under the chat box has an **Effort** slider in place of the submenu, with a stop for each level the model takes, from faster to smarter. The menu stays open while you move it.
- **Fast mode is one click in the model menu.** Under the effort slider, **Fast mode** switches the current model's faster, dearer tier on or off and shows its price. A model that has none says so, where the choice used to disappear. Flex and Ultrafast are under **Other speeds**.
- **Prices are back in the model menu.** Each model's price stands beside its name again, and **Recent models** show the effort you used them with.
- **AI Usage counts fast answers on your own OpenAI key at the fast price.** They were estimated at the standard one, about half.
- **Slides takes the place of Concepts.** Concepts is no longer a place of its own, on the Mac or the iPhone: its row in the sidebar is **Slides**, a link to a concept card opens the card in its deck, and on the iPhone, Home has **Chat** and **Slides** at the top.

## 1.7.33 (build 433) — 2026-12-30

**Highlights:**
- **Slides made in a chat open in ForeverLM.**

- **Slides made in a chat open in ForeverLM.** Ask a chat for a slide or a deck and the reply shows it as a picture; click it and it opens beside the chat, where slides are shown. The slides go into a deck by themselves, and the chat looks at each one and fixes its layout before it answers. A link to a slide no longer opens a page in the Browser first, and neither does any other foreverlm.com link to something in your library.

## 1.7.32 (build 432) — 2026-12-30

**Highlights:**
- **An update never restarts ForeverLM while you may be reading.**
- **Prof opens only when you open it.**
- **Your concept cards are in decks under Slides.**
- **Slides of new talks come out as slides.**
- **An assistant can add a PDF of any size.**

- **A slide under another says something new.** Claude, ChatGPT and chat in the app put a slide under another only when it adds something, such as a mechanism, an experiment, a number, an example or a limit, and no longer make one that repeats it in other words.
- **An update never restarts ForeverLM while you may be reading.** With **Automatic updates** on, the Mac app installed a new version after five minutes without a key or pointer move, which a page of a paper can easily take. It now waits until the screen is locked or asleep, or until nobody has touched the Mac for an hour.
- **Prof opens only when you open it.** A new window, or the app coming back after an update, used to go to Prof's page by itself, also over what you were reading. It now stays on what you had open, or on a blank chat. **Home** is a new chat again, and **Prof** has a row of its own under **New chat**. If you open Prof and go on to something else while it is loading, it no longer comes to the front afterwards.
- **Prof's overnight note is always a note.** Some mornings it was a line of code with an id in it instead of sentences. Such a line is no longer written, and one already there is hidden.
- **Slides of new talks come out as slides.** When a talk was filmed in a room or beside a webcam, its slides are now cut out and squared up as they are taken. Moments that show only people are hidden, and a video of people talking gets no slides. The whole pictures are kept.
- **A canvas of figures from papers shows them in your Space.** A canvas's picture in the grid now also comes from figures you cut out of a paper, slides cut out of a talk and pages of a PDF. Such a canvas used to show only white boxes.
- **An assistant can add a PDF of any size.** PDFs over 100 MB were refused when your assistant made a deck of slides from one, imported it as a paper, an article or a book, or attached it to a paper. The limit was meant for files ForeverLM reads into memory in one go, and a PDF is read from disk page by page. It is also gone for EPUB and Kindle books and for videos. Text files, pictures and meeting transcripts keep it.
- **Your concept cards are in decks under Slides.** A set of concept cards is a deck now, with the sets that open from a card under that card and their names kept; cards in no set are together in **Single Slides**, and your stories are listed there too. A card looks and works as it did, with its words, links, sources and quiz, and what you were graded on stays. **Review** at the top of a deck asks you about its cards. New cards are put in by themselves. Concepts stays for now.

## 1.7.31 (build 431) — 2026-12-30

**Highlights:**
- **ForeverLM works less in the background while assistants save.**
- **Every OpenAI model runs on your own OpenAI key.**
- **A talk's slides can be cut out of the picture.**
- **A talk's slides stand beside the playing video.**
- **A beta reaches your Mac within minutes.**

- **ForeverLM works less in the background while assistants save.** Every save had it look through the whole library for text to index, even when there was none. It now rests between looks. Something you save meanwhile can be found by search up to a minute later.
- **A beta reaches your Mac within minutes.** With beta releases on, ForeverLM on the Mac now looks for a new one every ten minutes instead of every hour, and installs it by itself once you are away from the Mac.
- **A talk's slides can be cut out of the picture.** Where a talk was filmed in a room or beside a webcam, an assistant can look at its frames, cut the slide out and square it up, so the deck looks like the speaker's own, and leave out moments that show only people. The whole pictures are kept, so a cut can be corrected or taken back.
- **A talk's slides stand beside the playing video.** Click one to go to that moment; the one on screen is outlined. **⋯ › Video › Hide Slides Beside Video** puts them away.
- **Every OpenAI model runs on your own OpenAI key.** With an OpenAI key in ForeverLM (the one voice mode uses), GPT chats and background work, GPT Image pictures and OpenAI transcription now go straight to OpenAI and are paid from your OpenAI credits, not through OpenRouter. If OpenAI refuses a call, for example because the credit is used up, ForeverLM says so and does not charge OpenRouter instead. AI Usage marks these calls **BYOK**. Claude keeps running through OpenRouter on the Anthropic key you added there.

## 1.7.30 (build 430) — 2026-12-30

**Highlights:**
- **A slide you click in a deck shows at once.**
- **The app keeps going while slides are saved, and uses less memory.**
- **Scrolling through Slides no longer holds up the app.**
- **A slide on a canvas no longer stays only a title because its page was slow to load.**
- **A canvas has a picture in your Space.**
- **A canvas can hold far more than 5,000 cards and still sync.**

- **A slide you click in a deck shows at once.** The large slide in the middle waited until its own page was drawn. Its picture now stands there right away, and the live page takes its place when it is ready. The slides next to it are made ready ahead of time, and a new deck of pictures or PDF pages appears sooner.
- **The app keeps going while slides are saved, and uses less memory.** Every slide saved had an open canvas read the whole library again, several times at once and partly on the thread that draws the app, so it could stop for seconds. A canvas now reads the library once at a time and in the background, and a slide's page is opened again only when it changed. **Undo** keeps only what each edit changed, where it kept the whole canvas twice for every edit.
- **A slide on a canvas no longer stays only a title because its page was slow to load.** While the Mac was busy, a slide whose page took too long was passed over until the next start, and a page that never finished loading could hold up all the pictures after it. Such a page now gives up its place after 20 seconds and is tried again.
- **A canvas has a picture in your Space.** In the grid, a canvas showed only an orange symbol. It now shows its first slide, or its first four where it has several side by side, with a slide's cover when it has one. A canvas of ideas and sources shows a small drawing of how its cards lie.
- **Scrolling through Slides no longer holds up the app.** Slides that had no picture yet were all drawn at once as they went by. Now a few are at a time, the ones on screen first.
- **A canvas can hold far more than 5,000 cards and still sync.** A large canvas now goes to iCloud in 32 pieces instead of one, and a change sends only the pieces it touches. A canvas that is nearly full moves over by itself when you open this version, with every card where it was. A canvas shared with a team keeps the limit of about 5,000 cards, and Settings › Data & Privacy › iCloud says when one gets near it. A Mac on a version before 1.7.25 doesn't show later changes to a canvas kept this way.

## 1.7.28 (build 428) — 2026-12-30

**Highlights:**
- **A canvas with thousands of slides keeps up:** a change to it, or a slide an assistant saves, no longer holds up the app.

- **A change on a canvas with thousands of slides no longer holds up the app.** The Mac now gives the canvas only the cards that changed, where it gave it all of them again each time, and an assistant's check of the layout (`lint_canvas`) takes far less time on a canvas with many stacks.
- **Saving slides no longer holds up the app.** Each slide an assistant saved made the canvas look up how you had graded every slide you have, one by one, which took seconds with thousands of them.

## 1.7.27 (build 427) — 2026-12-30

**Highlights:**
- **Slides have a place of their own in the Space.** The slides of one book or topic are a deck, with no canvas needed: slides small at the left, one large beside them, arrow keys through them all.
- **Assistants can save slides straight into a deck,** and make one from slides on a canvas, a talk or a PDF.

- **Slides have a place of their own in the Space.** A book's or a topic's slides are one deck now, with no canvas needed: its slides are listed small on the left, each under the one it goes deeper into, and the one you are on is large beside them and can be clicked. The arrow keys go through the whole deck. Drag a slide in the list to move it or put it under another. The slides of your talks, recordings and PDFs are in the same place, under **Talks and PDFs**. A slide can be in a deck and on a canvas at once.
- **Assistants can save slides straight into a deck.** `save_slides` takes a `deck`, and `save_slide_deck` makes one from slides you have, from a slide on a canvas with everything under it, or from a talk or a PDF, each page a slide.
- **An update installs by itself on every Mac that has automatic updates on.** Where updates were already set to download in the background, one could wait, ready, for an hour or longer after you had left the Mac.
- **Less to wait for when the Mac wakes.** Two small pieces of work, for the day's plan and for the bell, no longer add to a pause as you come back to the Mac.

## 1.7.26 (build 426) — 2026-12-30

**Highlights:**
- **Slides on a large canvas stay pictures.** With more than about a thousand, many turned into only their titles.
- **A canvas with thousands of slides opens without holding up the app,** and takes far less memory.
- **Windows in full screen come back in full screen** after an update, each on its own display.

- **Windows in full screen come back in full screen** after an update or a restart, each on its own display.
- **A canvas with thousands of slides opens without holding up the app.** The slides' pictures are now read in the background, where the app could stand still for two seconds about a minute after it started.
- **Slides on a large canvas stay pictures.** With more than about a thousand slides, many turned into only their titles, for minutes or longer after each start: the Mac kept room for too few of their pictures and had to make the rest again. It now keeps a small picture of every slide, and sharper ones load for the slides you are looking at, so a canvas with thousands of slides also takes far less memory. A slide whose picture is still to be made goes first when it is on screen.

## 1.7.25 (build 425) — 2026-12-30

**Highlights:**
- **The canvas stays smooth while an assistant adds slides,** also with thousands of them on it.
- **Changes made to one canvas in two places at the same moment are both kept.**
- **A canvas that is getting too large to sync says so,** in **Settings ▸ Data & Privacy ▸ iCloud**.

- **A canvas that grows too large to sync says so.** A canvas holds about 5,000 cards before iCloud stops taking it, and nothing used to tell you. Settings › Data & Privacy › iCloud now names a canvas that is nearly full, and a note in the app says when one has stopped syncing, so its latest changes are only on that Mac.
- **Changes made to one canvas in two places at the same moment are both kept.** An edit on your Mac could replace one an assistant had just made while the Mac was asleep or busy.
- **A slide lists every source it links.** A source linked as `https://foreverlm.com/open/source/…`, the way ChatGPT writes it, was left out of the slide's sources; it is added when the slide is saved now.
- **The canvas stays smooth while an assistant adds slides.** On a canvas of thousands of slides, each call that put slides under others held up the app for a second or more. All of a call's slides now go down in one step, and if one of them can't, none moves.

## 1.7.24 (build 424) — 2026-12-29

**Highlights:**
- **Drag slides from one canvas to another** in another window or on another display. Hold **⌘** to move them instead of copying.
- **All your slide decks in one place:** **Slides** in the Library lists every talk and PDF with slides, and **Decks** puts their slides on a canvas.
- **Zoom each display on its own** when a canvas is across two: **View ▸ Zoom Displays Separately** (**⌥⌘Z**).

- **An assistant can change many slides at once.** `save_slides` with a folder now also changes slides saved before: an entry in `slides.json` that names a `slide` gives it the folder's page and files, where it stands on its canvases.
- **All your slide decks in one place, and on a canvas.** The Library has **Slides**, beside Recent: every talk and recording whose slides were taken, and every PDF of slides, with a search that also finds a slide by what is written on it. On a canvas, the **Slides** button now has **Decks**: open one, choose the slides you want and press **Put on Canvas**. While you page through a talk's slides, a button puts the one you see on a canvas. A slide's **Sources** icon leads back to its moment in the talk or its page in the PDF.
- **Drag slides from one canvas to another.** With two canvases open in two windows, on two displays or side by side, drag a slide or a whole group out of one and let go on the other: it lands there with everything under it, and stays on the first canvas too. Hold **⌘** as you let go to move it instead. **⌘Z** takes it back.
- **Zoom one display of a canvas on its own.** With a canvas across two displays, **View ▸ Zoom Displays Separately** (⌥⌘Z) lets each display zoom and move by itself: the whole canvas on one, a slide up close on the other. Cards still drag from one to the other. Choose it again and the two are one canvas, going on from the display you are using.

## 1.7.23 (build 423) — 2026-12-29

**Highlights:**
- **Updates install by themselves** once you have been away from your Mac for five minutes. **Automatic updates** in Settings turns it off.
- **Dragging a stack of slides** follows the pointer, and the stack keeps its own slides wherever you drop it.
- **Copy, cut and paste slides** on a canvas with **⌘C**, **⌘X** and **⌘V**, also onto another canvas.
- **Export the slides you right-click** as PowerPoint, or as HTML slides that stay live.
- **Windows reopen on the display they were on** after an update.
- **A link to a card on a canvas** ends at that card, in the window where you see the canvas.

- **Windows reopen on the display they were on.** After an update, a second ForeverLM window that filled an external display could open on the Mac's own screen instead.
- **A canvas across two displays never ends up on a third.** When one of its displays goes away for a moment, or isn't there yet as ForeverLM starts, macOS could leave the second window on the Mac's own screen. It now closes until that display is back, and returns to it with the same view.
- **Copy and paste slides on a canvas.** Choose one or more, press **⌘C**, and **⌘V** sets them down at the pointer, on the same canvas or on another one; **⌘X** moves them. Everything under a slide comes along, as it was arranged. On another canvas it is the same slide, so a change to it shows on both; pasted on the canvas it is already on, it is a new slide you can change on its own. **Cut**, **Copy** and **Paste** are in the right-click menu too, and work for every other card and for a region.
- **ForeverLM on the Mac installs updates by itself.** Once you have been away from your Mac for five minutes, a new version downloads, installs and brings your windows back, with nothing to click. It waits while something is playing, recording or being made, and while an assistant is at work. **Automatic updates**, above Beta releases in Settings, turns it off; **Update** then waits for your click, as before. Clicking it still installs at once either way.
- **Export the slides you right-click, as PowerPoint or as HTML slides.** Right-click a slide on a canvas and choose **Export ▸**: the slide goes into a deck with the slides under it, in the canvas's order. Choose several to export just those, or right-click the empty canvas for all of it. **PowerPoint…** makes each slide a picture that fills its page. **HTML Slides…** is new: one file that opens in any browser, offline, with the slides live, so what moves or can be clicked still does. The canvas's own **Export** menu has it too.
- **A change to a canvas no longer stops ForeverLM for a second or two.** In a large library, each change made the app look for every source's picture on disk before it answered a click again. It now looks while you work on.
- **A stack of slides keeps its own slides wherever you drop it.** A folded stack dropped near other slides could take some of them in and lose some of its own, because it still counted the room it needs when open. Each slide now knows which stack it is in, so a folded stack can lie anywhere, and nothing it covers goes with it.
- **Dragging a slide with its stack follows the pointer.** On a canvas of about 600 slides each move of the pointer took a third of a second, and longer the more slides there were, so a stack followed in jumps. It now takes a few milliseconds.
- **A link to a card on a canvas ends at that card.** With several windows open, it opens in the one where you see that canvas, also when the canvas is across two displays, and no longer in one on another desktop. It goes to the card at once, where it first read the library and left you at other cards meanwhile. The view you had when the app was quit, or a window still taking its size, no longer moves it away from the card.

## 1.7.22 (build 422) — 2026-12-29

**Highlights:**
- **A canvas with thousands of slides stays quick** while you zoom and move.
- **A large stack of slides can be laid out as a map:** ask an assistant to tidy it.
- **Far less memory** while sources are added or your talks get their slides.

- **A canvas with thousands of slides stays quick.** Zooming and moving on a canvas of about 2,700 slides, most of them folded under others, took up to three times as long for each frame as on a canvas of 600; it now takes about the same.
- **An assistant can lay a large stack of slides out as a map.** `canvas_region` takes `tidy_slides`: everything under a slide is laid out afresh, at every depth and in its order, about as wide as it is tall, and folded or opened with it. A book of 600 slides under one slide had become a single column.
- **ForeverLM on the Mac uses far less memory while sources are added or change.** Each source saved made a full copy of the search index, over a gigabyte in a large library, so the app could grow to 5 GB while your talks got their slides. The index is now changed in place.
- **A few videos that can't be read no longer hold up the slides of the others.** They are tried last.

## 1.7.21 (build 421) — 2026-12-29

**Highlights:**
- **Slides are items of their own,** no longer pages of one huge site. You find them on your canvases and in their **Slides** search.
- **Every card on a canvas has a link:** **Copy Link** opens ForeverLM on that canvas, at that card.

- **Link straight to a card on a canvas.** A card's **Copy Link**, in its right-click menu, now copies a link such as `https://foreverlm.com/open/canvas/<canvas>#slide:<slide>` that opens ForeverLM on that canvas and flies to the card, from a chat, an email or a browser. If the card is folded away, what hides it opens. Every kind of card has the link, slides included, and pasted on another canvas it is still the card. An assistant that puts a card on a canvas, or changes one there, gives you this link instead of one that opens the slide's page by itself. The iPhone has no canvases, so there the link opens the slide, page, source or chat the card stands for.
- **Slides are items of their own.** A slide made by a chat or an assistant used to be a page of a site, so a deck sat among your sites as one huge site. Now each slide is kept by itself, with its own title, sources and earlier versions: you find it on the canvases that hold it and in their **Slides** search, and Sites lists only sites. A slide can still be clicked and can move. Assistants make, read, change and delete them with `save_slides`, `list_slides`, `get_slide`, `edit_slide` and `delete_slide`, and `move_site_slides` turns the slides a canvas shows out of a site into slides of their own where they are, with the slides under them, their covers and their review schedule; the site stays as it was.
- **A slide an assistant puts under another brings the slides under it.** They used to stay behind where the slide had been.

## 1.7.20 (build 420) — 2026-12-29

**Highlights:**
- **Hide the assistants' pointers:** turn off **Assistants' Pointers** in the View menu. Each app now shows one pointer, not one for every step.
- **Assistants stay on the canvas they opened,** so an edit no longer lands on the one you have open.
- **One click puts a slide's cover back:** the button in the slide's top right corner.

- **Hide the assistants' pointers on a canvas:** turn off **Assistants' Pointers** in the View menu, or in the canvas's menu under **Show**. It holds for every canvas until you turn it on again. Zoomed out, the pointers are also smaller and show their name only while your mouse is at them.
- **Claude and other connected assistants stay on the canvas they opened.** Each of their steps counted as a new assistant, so one that opened a canvas could make its next edit on the one you had open. A step that doesn't say which canvas it is for is now refused when that could happen, and `undo_canvas` finds the assistant's own last edit again.
- **Click to put a slide's cover back.** Point at a slide whose cover is off and click the button in its top right corner; a click on the cover takes it off again. It works while the slide is playing too.

## 1.7.19 (build 419) — 2026-12-29

**Highlights:**
- **Slides stay where you put them:** when an assistant adds slides under a slide, every other stack on the canvas stays whole.
- **Assistants work beside you on a canvas:** each has its own view, selection and Undo, and shows as a pointer with its name.
- **A canvas across two displays comes back in full screen** after an update or a restart.

- **Putting slides under a slide leaves every other stack on the canvas whole.** When an assistant did it, everything lower on the canvas moved down to make room, in other columns too, so rows slid out of the stacks they were in and seemed to be gone. A slide now moves with all the slides under it or not at all, and only what stands in the same place makes room.
- **An assistant works on a canvas beside you, not through your window.** It has its own view, selection and Undo, and you see it as a pointer with its name at the cards it last changed. Your view, selection, tool and the canvas you have open stay as you left them, and **⌘Z** takes back only what you did. Your view moves only when you ask to be shown something.
- **Less happens under the mouse while an assistant edits a canvas.** A hidden window that photographs slides came and went for every slide, the whole library was read again after each edit, and your own canvas drew the assistant's screenshots. None of that happens now.
- **The second display's canvas comes back in full screen.** After an update or a restart it opened below the menu bar, also when it had been in full screen.

## 1.7.18 (build 418) — 2026-12-29

**Highlights:**
- **One slide shows one thing:** Claude, ChatGPT and chat in the app no longer put several slides in one, with tabs, steps or Next and Back. Each part becomes a slide of its own under the first.

- **One slide shows one thing.** Assistants (Claude, ChatGPT and chat in the app) no longer put several slides in one, with tabs, steps or Next and Back: each part becomes a slide of its own under the first. A slider, a build-up or a moving part that brings the one picture to life stays welcome. Every tool that makes or changes a slide now says so, and a save that still looks like several slides in one is pointed out to the assistant.

## 1.7.17 (build 417) — 2026-12-29

**Highlights:**
- **Lectures filmed mostly on their speaker get their slides too.** Videos passed over before are looked at again, in the background.
- **A logo fills its cover** after a restart too, with no white beside it.

- **A logo on a colored tile with round corners fills its cover.** The tile's color goes on to the slide's edges, where white was left on both sides after the app was opened again.
- **Lectures filmed mostly on their speaker get their slides too.** ForeverLM took a talk for an interview when the camera kept cutting between the speaker and the slides, and left it alone. It now looks at more of such a video, keeps the slides and leaves out the shots of the speaker. Videos it passed over before are looked at again.

## 1.7.16 (build 416) — 2026-12-29

**Highlights:**
- **Any slide on a canvas can have a cover:** right-click it and choose Cover.
- **Covers fill the slide,** so you can see them from far out.
- **Ask chat to change a cover,** such as "make the background white", and it puts the new picture on the slide.
- **Whatever chat can make, it can now also change and delete,** such as a question, a lecture or a notebook's file.

- **Whatever an assistant can make in ForeverLM, it can now change and delete.** Sixteen tools fill the gaps: taking sources out of a notebook or off a goal; deleting an open question, a notebook's file, a lecture, a study practice, a learning bout, a canvas version, a source's text-to-speech audio, a share request of yours or a review guide; adding, changing and deleting a meeting's action items; renaming an Atlas; and reading a review guide. The chat in the Mac app has them too, and a chat about a paper or a notebook can now load nearly all of ForeverLM's tools, where it used to answer that it could not rename a course or change a meeting series.
- **Any slide on a canvas can have a cover,** also one under another slide or with nothing under it. Right-click it and choose **Cover**.
- **A stack's cover fills the slide.** A picture or logo is drawn without its empty edges, as large as the slide holds, and its background goes on to the slide's edges, so you can see it from far out.
- **A chat can put a changed picture on the canvas.** Asked to change a slide's cover ("make the background white"), the chat drew the new version and then could not put it on the slide. It now can, and the cover shows again if you had clicked it off. A chat with slides of a canvas attached can now always read and change that canvas, also a chat about a source, and reading a card story works for a slide that lies on a canvas.

## 1.7.15 (build 415) — 2026-12-29

**Highlights:**
- **The canvas's right-click menu on every slide,** also when the slide is playing, so Add to Chat, Explain and Cover are always there.
- **Words as a cover:** right-click the front slide of a stack and choose Cover, then Type Words.
- **Clear All in chat** takes out everything attached at once.
- **A canvas across two displays comes back** after an update or a restart, from the next restart on.

- **A canvas across two displays is still there after an update or a restart.** Quit or update ForeverLM while a canvas runs across two displays, and it opens again across the same two, with the same view. If one of them isn't connected, the canvas opens in its window as usual. **Stop Extending Canvas** ends it for good.
- **The rows over a concept card are never cut through.** Deep in a story, the rows of cards scrolled up under its title and the top one was sliced through its name. Now only whole rows show, and the ones above are a scroll away.
- **A stack's cover can be just words.** Right-click a slide that has slides under it, choose **Cover ▸ Type Words…** and type them on the slide: they are drawn as large as the slide holds, so you can read them when you zoom out. A click shows the slide, as with a picture. You can also ask for it in chat.
- **Every slide on a canvas has the same right-click menu.** A slide drawn large and clicked twice plays its page, and a right-click there brought up the Mac's text menu (**Look Up**, **Translate**) in place of the canvas's own, so **Add to Chat**, **Explain** and **Cover** were out of reach. The canvas's menu now comes up on every slide and figure, playing or not, at every size.
- **Clear everything attached to a chat at once.** With a canvas and its cards over the message box, **Clear All** after them takes out the canvas, every card (also those behind **+8**) and whatever else is in context. What you typed stays.

## 1.7.14 (build 414) — 2026-12-29

**Highlights:**
- **Explain slides in your own words:** open a concept card made of many cards, choose Explain, and ForeverLM asks about the biggest gap. Start Review in Memory brings those slides back before you forget them.
- **Give a stack of slides a cover on the canvas,** such as a logo, so you see what it is about when you zoom out. Click the cover to see the slide.
- **The second display shows only the canvas,** without the label and the Stop Extending button.

- **Give a stack of slides a cover on the canvas.** Right-click a slide that has slides under it and choose **Cover ▸ Choose Picture…**: the picture or logo lies over the slide at every zoom, so you see what each stack is about when you zoom out. Click it to see the slide, and right-click ▸ **Put Cover Back On** to cover it again. You can also ask in chat for a stack to get a picture as its cover.
- **The second display shows only the canvas.** The "Canvas, extended" label and its Stop Extending button are gone; **Stop Extending Canvas** is in the View menu and the canvas's own menu.
- **Explain slides in your own words, and be asked about the gaps.** A concept card made of many cards has an **Explain** button beside **Map**, on the Mac, iPhone and iPad. **This Card** shows the open card's picture with its title and words covered and asks what it shows; type or say it, and you get one question back about the biggest gap. **How the Cards Fit Together** shows the cards of a set in order, without their words, and asks how each leads to the next and what they argue together. **Detail** sets how deep the questions go, from the main points only to every level under them; they stay within it unless you ask to go deeper. **Finish** lists what you explained and what to come back to. Each answer uses your chat model, and the review is kept with your other reviews.
- **What you explained comes back before you forget it.** **Start Review** in Memory now asks you to explain the slides due today, on the Mac, iPhone and iPad, as many as your daily minutes hold, and then goes on to the cards that are left. Every card that asks a question gets its turn, those about your newest sources first and a few a day, and once explained, a card or a set comes back after days, then weeks, sooner when it did not hold. Every review is kept with the question, your answer, how much detail was asked for, how it went and what was missing. The slides due are also listed one by one; on the iPhone and iPad these are from stories you opened there or reviewed before, and the newest few.
- **Explain the slides on a canvas.** Right-click slides on a canvas on the Mac and choose **Explain**: one by one, or how they fit together. The slides nested under a slide are its deeper detail.

## 1.7.13 (build 413) — 2026-12-29

**Highlights:**
- **Every YouTube talk in your library gets its slides,** without opening it. ForeverLM works through your videos in the background while your Mac is plugged in.

- **Every YouTube talk in your library gets its slides, without opening it.** ForeverLM goes through your videos in the background, newest first, and takes the slides of the talks; interviews and films are left alone, and it uses no AI. It works while your Mac is plugged in and on Wi-Fi or a cable, and waits when the disk is nearly full.

## 1.7.12 (build 412) — 2026-12-29

**Highlights:**
- **Search your slides from a canvas:** the Slides button beside a canvas's tools finds any slide in your library and puts it on the canvas.
- **Put a concept card's slide on a canvas,** with the slides that go deeper nested under it.

- **Search your slides from a canvas on the Mac.** The new **Slides** button beside a canvas's tools opens a search over every slide in your library: by title, by the words on it, or by the source it was made from, each with its picture. Click one and it goes on the canvas with the slides nested under it; one that is already there is shown to you where it stands. Nothing is put on a canvas until you choose it.
- **Put a concept card's slide on a canvas.** An open concept card that is a story of slides has **Put Slide on Canvas** in its ⋯ menu: choose a canvas and the slide on screen is set down there, with the slides that go deeper nested under it. **Lay Out on Canvas** now sets a whole story down the same way. Nothing goes on a canvas unless you put it there.
- **Explainers of new sources are slides:** one summary slide for each source, mostly picture, with slides under it that go deeper.

## 1.7.11 (build 411) — 2026-12-29

**Highlights:**
- **Choose which displays a canvas runs across:** pick any two in View › Canvas Displays, and ForeverLM remembers it for those displays.

- **Choose which displays a canvas runs across.** With more than two connected, **Canvas Displays** (in the View menu and the canvas's own menu) lists every two of them; pick one and the canvas goes there. Your pick is remembered for that set of displays. Until you pick, it takes two external displays, and the Mac's own screen only when there is just one other.

## 1.7.10 (build 410) — 2026-12-29

**Highlights:**
- **One canvas over two external displays:** with both connected, choose Show Canvas Across Both Displays in the View menu.

- **A canvas runs across two external displays, side by side.** With two connected, **Show Canvas Across Both Displays** (in the View menu and the canvas's own menu) fills them both with one canvas, wherever the window was: a pan or zoom on either moves both, a card can be dragged from one to the other, and **0** shows the whole canvas over the two. It used to go to whichever display was nearest, which could be the Mac's own. Stop, and the window goes back to where it was.

## 1.7.9 (build 409) — 2026-12-29

**Highlights:**
- **Talks already in your library get their slides when you open them,** not only newly added ones.

- **Talks already in your library get their slides when you open them.** ForeverLM skipped a video whose transcript was stored before you opened it, so only newly added talks could get their slides by themselves.

## 1.7.8 (build 408) — 2026-12-28

**Highlights:**
- **An invitation to a canvas opens the canvas,** and one you follow while ForeverLM is closed is no longer lost.

- **An invitation opens what it is for.** Accepting an invitation to a canvas now opens the canvas. An invitation followed while ForeverLM was closed is no longer lost.

## 1.7.7 (build 407) — 2026-12-28

**Highlights:**
- **Share a canvas and edit it together:** choose Share… in a canvas's ⋯ menu, and see each other's pointers and card moves live.
- **A team's Pages are on every member's Mac,** with their words, pictures and comments.

- **Share a canvas and edit it together.** **Share…** in a canvas's **⋯** menu invites people by email or with a link, to edit or only to look. Everyone sees the others' pointers and cards move as they happen, and iCloud brings the same to whoever was away. The cards show for everyone, pictures included, also when the paper, slide or Idea behind them is only in your library. **Stop Sharing** takes the canvas back. See [Share a canvas](/teams#share-a-canvas).
- **A team's Pages are on every member's Mac.** A Page one of you puts in a team, or changes there, now shows in the team on everyone's Mac, with its words, pictures and comments. Open it together and you see each other type; what each of you wrote while away is put together line by line.

## 1.7.6 (build 406) — 2026-12-28

**Highlights:**
- **Browse a talk's slides:** open a YouTube talk and click its slide count above the transcript. One slide large, what was said over it below, and every slide in a strip.
- **A YouTube talk's slides are there by themselves,** taken in the background after its transcript arrives.

- **Browse a talk's slides.** Open a YouTube talk and click **52 slides** above its transcript (or **⋯ › Video › Browse Slides**): one slide large, what was said over it below, and every slide in a strip at the bottom. The arrow keys and Space go from slide to slide, and **Play from 12:03** plays the talk from the slide you are on. Right-click a slide beside the transcript for **Browse Slides from Here**. Meeting recordings whose slides you captured have **Browse Slides** too.
- **A YouTube talk's slides are there by themselves.** ForeverLM takes them in the background after the transcript arrives, or when you open a video that has none yet. It first reads a few frames on your Mac, so an interview or a film is left alone, and it uses no AI. **⋯ › Video › Show Slides** still takes the frames of a video it passed over.

## 1.7.5 (build 405) — 2026-12-28

**Highlights:**
- **Sources on a canvas slide opens on the first click,** where it used to need three.

- **Sources on a canvas slide opens on the first click.** The button in a slide's bottom right corner used to need three: one to choose the slide, one to wake it, one to press. A click anywhere else on a slide still only chooses it, and dragging works as before.

## 1.7.4 (build 404) — 2026-12-28

**Highlights:**
- **The slides under a slide never show a title or a colored box on the Canvas,** also while an assistant is changing them.
- **Zoom recordings can go to the Trash by themselves once their transcript is saved:** turn it on in Settings › Sources › Zoom Transcripts.

- **The slides under a slide never show a title or a colored box on the Canvas,** also while an assistant is changing them. They now belong to their slide wherever the two stand; before, one moved a few points could turn up as a colored region with a title. Canvases that hold such a region are cleaned when you open them, and every slide stays where it is. Assistants have one way to put slides under a slide: `canvas_region` with `under`.
- **Zoom recordings on your Mac can clean themselves up.** Turn on **Move transcribed recordings to the Trash** in Settings › Sources › Zoom Transcripts, and a recording goes to the Trash about an hour after its transcript is saved. ForeverLM first checks that the transcript covers the whole recording; one that is missing or may be incomplete keeps its recording, and so does a recording Zoom has not converted. Recordings transcribed by ForeverLM before this version stay too. Transcripts, saved chats and Zoom's caption files are never moved, and a recording you put back stays. It is off until you turn it on, or ask an assistant to.

## 1.7.3 (build 403) — 2026-12-28

**Highlights:**
- **The update window says what is new before you install:** the highlights of the new version and of any you skipped.
- **A source clicked on a slide opens beside the Canvas,** and the slide stays as it was.
- **Saving slides no longer keeps the Mac busy for minutes.**
- **Canvas slides stay up to date as you edit them:** zooming out no longer brings back the old preview.

- **Saving a site with slides on a canvas no longer keeps the Mac busy for minutes.** After each new picture of a slide the app read and searched the whole site again; it now reads a site once for each save. A slide is photographed again only when its page, or a file its page uses, has changed.
- **A source clicked on a slide opens beside the Canvas,** and the slide stays as it was. A source in your library opens in the Reader and any other link where Settings says links open. The slide used to turn white, or nothing happened.
- **The Mac's update window says what is new before you install.** It lists the highlights of the new version and of any you skipped, above **Install Update**. The What's New sheet no longer repeats them after the update; it is still under **ForeverLM → What's New in ForeverLM…**.
- **Canvas slides stay up to date as you edit them on the Mac.** Zooming out after you or an agent changes a slide no longer brings back the old preview.

## 1.7.2 (build 402) — 2026-12-28

**Highlights:**
- **A paywalled paper counts as new when its full version arrives:** it moves to the top of Papers, Recent and Prof's **Newest in your library**.

- **A paywalled paper counts as new when its full version arrives.** Once a paper you had only behind a paywall gets its PDF or full text, whether you attach it, a recheck finds it or an assistant adds it, it moves to the top of Papers, Recent and Prof's **Newest in your library**, on every device. Taking the paywalled mark off by hand does not move it.

## 1.7.1 (build 401) — 2026-12-28

**Highlights:**
- **Prof always shows what you added last:** the newest eight things in your library, newest first, lead today's briefing on the Mac and the iPhone.

- **Prof always shows what you added last.** **Newest in your library** is now the first part of today's briefing: the last eight things you added, newest first, whenever they came in. It updates while Prof is open, on the Mac and the iPhone. It used to be written once in the night, show three at most, and leave out anything listed further down.

## 1.7.0 (build 400) — 2026-12-28

**Highlights:**
- **Courses work without videos:** a lecture can be a page with pictures, animations and text, with a picture of its own in the course.

- **Courses work without videos.** A lecture can be a page with pictures, animations and text. It opens beside the course on the Mac and full screen on the iPhone and iPad, checks off when you open it, and counts in the course's progress. The course shows the picture that comes with its pages, and its quizzes lock nothing. Each lecture shows its title once, with a picture of its own.

## 1.6.12 (build 399) — 2026-12-28

**Highlights:**
- **An id never shows in a reply:** Prof's notes and every chat name the chat, notebook, page or source with a link that opens it.

- **An id never shows in a reply.** Prof's notes and every chat name the chat, notebook, page or source with a link that opens it, on the iPhone too, where chat links now open.

## 1.6.11 (build 398) — 2026-12-28

**Highlights:**
- **A canvas never opens empty without saying so:** slides keep their place and picture, and a canvas that needs a moment shows that it is loading.

- **A canvas never opens empty without saying so.** Slides whose site has not reached this Mac yet keep their place and the picture they had, a library that could not be read no longer takes cards off a canvas, and a canvas that needs more than a moment to open shows that it is loading.

## 1.6.10 (build 397) — 2026-12-28

**Highlights:**
- **A canvas is whole the moment ForeverLM opens:** its cards and slides show at once as they last were, with no empty boxes.

- **A canvas is whole the moment ForeverLM opens.** Its cards and slides show at once as they last were, while the library is read behind them. A canvas opened at a restart used to wait until something else had read your pages and sites, and could show empty boxes until then.

## 1.6.9 (build 396) — 2026-12-27

**Highlights:**
- **Slides folded under a slide are a clearer stack on the Canvas:** point at the bottom of the slide and click the arrow to open or fold them.

- **Slides folded under a slide show as clearer sheets on the Canvas,** with a small number when there are several. Point at the bottom of the slide and the sheets slide out with an arrow; click there to open the row or fold it again.

## 1.6.8 (build 395) — 2026-12-27

**Highlights:**
- **The Canvas opens whole,** with every slide's picture there at once instead of empty boxes.
- **Every row of slides under a slide looks the same,** whoever made it.

- **The Canvas opens whole.** After ForeverLM started, a canvas of slides showed only empty boxes for a while, and slides whose picture was ready waited for ones whose picture had to be made. The plane now stays empty until its cards are there, and every picture already made shows at once.
- **Every row of slides under a slide looks the same on the Canvas,** whatever color or size an assistant gave it: gray, joined to its slide by a line, each slide in its own shape.

## 1.6.7 (build 394) — 2026-12-27

**Highlights:**
- **A slide just added to the Canvas is only the slide,** with no title or site name under it while its picture is made.

- **A slide just added to the Canvas is only the slide from the start.** Until its picture was made it stood there as a pale card with its title and its site's name under it.

## 1.6.6 (build 393) — 2026-12-27

**Highlights:**
- **A click on the Canvas clears the selection with every tool,** the arrow and the hand too.
- **No title over the slides under a slide,** only the arrow with their number.

- **A click lets go of what is selected on the Canvas with every tool.** With the arrow or the hand chosen in the toolbar, a selected box, slide or arrow stayed selected wherever you clicked.
- **No title over the slides under a slide.** Only the arrow with their number stands there, on the Canvas.

## 1.6.5 (build 392) — 2026-12-27

**Highlights:**
- **Every row of slides under a slide looks the same on the Canvas:** no old green box or title around some of them.

- **Every row of slides under a slide looks the same on the Canvas.** One set down a little lower than usual, as an assistant may, kept the old green box and title, and PowerPoint export did not put its slides right after their slide.

## 1.6.4 (build 391) — 2026-12-27

**Highlights:**
- **Get PDF on a bioRxiv or medRxiv paper shows the page it opens,** with the site's human check in front.

- **Get PDF shows the page it opens.** Pressing **Get PDF** on a bioRxiv or medRxiv paper opened its page in Browser and then the paper itself in the Reader on top of it, so the site's human check was out of sight. The Reader now stays shut. **Mark as Paywalled**, **Metadata incomplete** and **Show Log** on a paper's row no longer open the paper either.

## 1.6.3 (build 390) — 2026-12-27

**Highlights:**
- **Slides on the Canvas show their newest picture** at every zoom, and no longer blink while you zoom.
- **The Add to canvas panel is gone:** press **/** or type in the find field to add something.

- **Pictures in a slide no longer blink while you zoom the Canvas.** A large picture could be missing for a moment as the slide went from its picture to the live page. The live page now takes over only once all of it is drawn, and never in the middle of a zoom.
- **A slide on the Canvas looks the same at every zoom after you change it.** Zoomed out, a slide could keep showing the picture it had before its site was saved, while zoomed in it showed the new one. Now only the slides that changed are drawn again, a few seconds after the save, and a slide playing on the canvas changes to the new page too.
- **The Add to canvas panel is gone from the canvas,** with its button and the **L** key, so the canvas has that room. To add something, press **/** or type in the find field: both search your sources, ideas, notebooks and clips, and a clip is now found by its paper's title too.

## 1.6.2 (build 389) — 2026-12-27

**Highlights:**
- **Slides nested on the Canvas look quieter:** a small stack with a count when folded, a row joined by one thin line when open.

- **Slides nested on the Canvas look quieter.** Folded away, they are the edges of a small stack under their slide, with a count: click either to open them. Open, they stand in a row joined to their slide by one thin line, with the name small and gray. The green titles and boxes are gone.

## 1.6.1 (build 388) — 2026-12-27

**Highlights:**
- **Papers leave Processing much sooner:** an import waits for the title, authors, venue and year, and no longer for the whole text to be cleaned.

- **Papers leave Processing much sooner.** A paper Claude adds is done as soon as its title, authors, venue and year are read; before, it said "Looking up paper metadata…" until its whole text had been cleaned too, and only three papers went at a time. The cleanup now runs in the background, as it already did for papers you add yourself. Reading those details is quicker as well: when the background model has not answered after 15 seconds, its backup model is asked, and papers waiting for their details are read three at a time instead of one by one. A paper whose text is already waiting for cleanup no longer goes back to "Waiting to extract metadata…".

## 1.6.0 (build 387) — 2026-12-27

**Highlights:**
- **Conferences on the Board:** what is coming up, the next one first, with where it is.
- **Professors on the Board:** who you want to talk to, where they work, and links to their companies and patents.

- **Conferences and Professors lists on the Board.** **Conferences** keeps what is coming up, the next one first, with where it is. **Professors** keeps who you want to talk to and where they work, with room for links to their companies and patents and how to license their technology. Both are on the Mac, iPhone and iPad, and an assistant can add to them. On the iPhone, the Board's scopes are now a menu. See [Board](/board#conferences-coming-up).

## 1.5.0 (build 386) — 2026-12-27

**Highlights:**
- **bioRxiv and medRxiv papers find their free copies,** and are no longer called paywalled.
- **Drop a slide on another slide to nest it on the Canvas,** to any depth.
- **Group cards under a name from the right-click menu,** or with ⌘G.

- **bioRxiv and medRxiv papers find their free copies, and are no longer called paywalled.** A preprint saved from its page was looked up with its version ("v1") in the DOI, which no index knows, so it got no authors and its open copy in PubMed Central was missed. It is now looked up by its real DOI. A preprint saved from medRxiv's page with the PDF in it ("Full Text + PDF") also finds its PDF. When bioRxiv or medRxiv asks whether you are human, the paper's row under Papers that need attention offers **Get PDF** in place of Mark as Paywalled: answer the check once in Browser and the PDF is saved.
- **Drop a slide on another slide to nest it on the Canvas.** A box opens under the slide with the dropped one in it, or the slide joins the box that is there, at the place you choose. Slides in a box nest the same way, to any depth, a slide carries its box when you move it, and PowerPoint export puts a box's slides right after their slide.
- **Group cards under a name from the right-click menu.** Select them, choose **Group and Name…** (or press ⌘G) and type the heading. The frame no longer runs over the card beside it.

## 1.4.6 (build 385) — 2026-12-27

**Highlights:**
- **No popup when you point at a card on the Canvas.** Tap Space on a selected card to see its title and notes.

- **Pointing at a card on the Canvas no longer opens a popup beside it.** Its title and notes still open when you ask: select the card and tap **Space**.

## 1.4.5 (build 384) — 2026-12-27

**Highlights:**
- **Slides on the Canvas no longer have their title and deck name under them.**

- **Slides on the Canvas are just the slides, now for every deck.** A slide that fills its page still had a line under it with a dot, its title and its deck. Slides already on a canvas lose it too.

## 1.4.4 (build 383) — 2026-12-26

**Highlights:**
- **Slides on the Canvas are just the slides,** and they stay pictures however far you zoom out.
- **The details panel opens only when you ask,** with ⓘ beside the tools.
- **A shorter ⋯ menu,** and the panel at the side is now called Add to canvas.

- **A slide on the Canvas is just the slide.** The line under it, with a dot, its title and its deck, is gone. A chosen slide can be dragged by any part of it, and one more click lets you press what is on it. In a PowerPoint export a slide now fills its slide, with no second title or deck name on it.
- **Slides, figures and pictures stay pictures however far you zoom out.** They used to turn into empty gray boxes, so a deck could not be seen whole. A region with slides in it, or mostly pictures, now keeps showing them too, and the lines that hold a sub slide under its argument stay.
- **The Canvas shows details only when you ask.** Choosing, dragging or adding a card no longer opens the panel at the top right. Press **ⓘ** beside the tools, or **I**, to see the details of what is chosen, and again to put them away.
- **The Canvas's ⋯ menu is shorter and lines up.** Both exports are under **Export**, and what the canvas shows is under **Show**. In every menu of the app, a row that opens another menu now has its icon and stands level with the rows around it.
- **The panel beside a canvas is called Add to canvas.** It was called Library, which did not say what it is for: it holds what is not on this canvas yet, to drag in. **Clips**, which lists the figures and passages you cut from every paper, now starts folded, so what is related to the canvas is not lost under it. The panel also remembers which sections you fold or open.

## 1.4.3 (build 382) — 2026-12-26

**Highlights:**
- **Put any card under another on the Canvas by dragging it there.** Lay your slides out anywhere, then let one go on the middle of another.
- **Hide what is under a card,** or everything below a level you choose.
- **Export a canvas as PowerPoint.** One editable slide per card; what you have hidden is in it as hidden slides.

- **A canvas as a PowerPoint file.** **Export as PowerPoint…** in the canvas's menu makes one editable slide per card, with its words and picture, each card's own cards right after it. What you have hidden is in the deck as hidden slides. Keynote and Google Slides open it too.
- **Put any card under another on the Canvas by dragging it there.** Lay your slides out anywhere, then let one go on the middle of another: it goes under that card, at any depth, and the rest of the canvas stays where you put it. Drag it out again and it is loose. The round **−** beside a card, or **.** (full stop), hides what is under it, and **Levels** in the canvas's menu hides everything below a level you choose. It works for notes, figures and PDF pages; a paper or a Doc let go on an idea is still linked as evidence.

## 1.4.2 (build 381) — 2026-12-26

**Highlights:**
- **Move whole arguments around in a mind map on the Canvas.** Drag a card and everything under it comes along. Drop it on another card to nest it, or between two to reorder.
- **One bar over a canvas, not two.** Its menu is the ⋯ beside the tools.

- **Move whole arguments around in a mind map on the Canvas.** Drag a card and everything under it comes along: let it go on another card to nest it there, or between two to reorder them, at any depth and from one mind map to another. A bar shows where it will land, and nothing else moves until you let go. Let go on the empty canvas and it becomes a mind map of its own. **⌥↑** and **⌥↓** reorder, **⌥→** nests and **⌥←** un-nests. The round **−** beside a card folds what is under it, as does **.** (full stop). A map that grows pushes its neighbours aside instead of running over them, and one **⌘Z** takes a move back.
- **One bar over a canvas, not two.** With tabs showing, the tab says the canvas's name and the second bar is gone; its menu is the **⋯** beside the tools.

## 1.4.1 (build 380) — 2026-12-26

**Highlights:**
- **A web of concept cards has a map.** It shows every card as a small picture with its title, and what each one leads to. Click a card to open it.
- **Small pictures of concept cards are no longer blank.**
- **The Canvas stays where you put it while an assistant works on it.** The cards it changed are ringed for a moment.

- **The Canvas stays where you put it while an assistant works on it.** Every card, region and arrow Claude, ChatGPT or ForeverLM's own chat added or changed used to fly your view to it, so a canvas being built jumped from section to section while you zoomed or read. Your view now stays put, and the cards an edit touched are ringed for a moment. A whole layout still comes into view when it lands on an empty canvas or one that was not open, and asking to be shown something still takes you there.
- **A web of concept cards has a map.** The button beside the rows, and **Show Map of This Web** in a set's menu on the Mac, used to list the sets as lines of text that were cut off. They now show every card as a small picture with its title: the top row side by side, and under each card the sets it opens, each in a box of its own. Sets under the same card stand beside each other, so down always means deeper. Click a card to open it, or a set's name or box to open its first card. The card you came from is marked.
- **Small pictures of concept cards are no longer blank on the Mac.** A card listed before its files had arrived through iCloud was photographed as a nearly white page, and that picture was kept. The Mac now waits for the files, and makes the pictures again.
- **No empty band over Concepts.** With tabs over the pane and the sidebar hidden, a card's rows and the list start at the top.

## 1.4.0 (build 379) — 2026-12-26

**Highlights:**
- **The arrow keys stay in the story you have open.** Right and left go through its cards, up and down between its rows.
- **ForeverLM draws stories of many cards itself,** with their rows, their text and a map of all the cards.
- **Tell your assistant what to change in a story,** also with no Mac awake.
- **Linear is no longer a plugin.**

- **A story made of many cards is shown by ForeverLM itself.** One concept card can hold a whole story, up to a book: a row of cards on top, and under any card one or more rows of its own, to any depth. The Mac, iPhone and iPad now draw those rows, the text, one sentence or two at a time, and the map of all the cards themselves, instead of one web page inside a card. Each device keeps your place in a story, a link such as `…/open/site/<id>#8.3` opens one card of it, and on the Mac the arrow keys go through it. It stays one item in Concepts.
- **Tell your assistant what to change in a story.** Two new MCP tools: `get_card_story` reads a story's outline or one of its cards, and `edit_card_story` changes words, adds, moves and removes cards and rows, all in one go, or previews it. `restore_site_version` takes a change back. Both work with no Mac awake, and `save_animation` saves a new story from its `story.json`.
- **On the Mac, the arrow keys stay in the story you have open.** Right and left go through its own texts and cards, up goes to the card above and down to the first card under it. They used to jump to the next concept card, also in the older stories that are web pages. The outer row of cards and the count at the bottom step aside while a story is open; **All Cards** at the top leads back.
- **Linear is no longer a plugin.** Its row in **Plugins**, its page, `@linear` in the chat and the six Linear tools are gone. Chats that used Linear stay as they were.

## 1.3.1 (build 378) — 2026-12-26

**Highlights:**
- **Links to a concept card open that card.** Opening one landed on the list of concepts while the Space showed another place. A link can now also point to one card inside it.

- **A link to a concept card opens that card, at one card inside it if you like.** On the Mac, opening `https://foreverlm.com/open/site/<id>` while the Space showed anything but Concepts landed on the list of concepts instead of the card. It now opens the card. For a web of cards, end the link in a card's code, as in `…/open/site/<id>#11c3`, and it opens there. A card still on its way from iCloud says so and opens when it arrives, on the Mac, iPhone and iPad.

## 1.3.0 (build 377) — 2026-12-26

**Highlights:**
- **Concept cards open into deeper cards.** A set can open under any card, as many levels down as you need. Rows of small pictures over an open card show where you are; click one to go there.
- **Change your library from your phone while your Mac sleeps.** With always-on access connected, Claude, ChatGPT and other assistants can add, edit, move and delete with every Mac closed.
- **Point at a piece of a concept card and say what to change.** Rest the pointer on a shape, label or arrow and tell your assistant. Every change can be undone.
- **More of the Mac app is in its menus, and Escape closes every sheet.** New Page, Find, Go To and Swap Panes have a place in the menu bar.
- **A crash while syncing is fixed.** The app could quit by itself after iCloud asked it to slow down.

- **Concept cards can be a web: sets that open under a card.** A set can now open from a card in another set, so a row of cards tells the story and each card can lead into one or more deeper sets, with no limit on how many or how deep. On the Mac, iPhone and iPad, Concepts lists only the sets at the top, with how many cards are deeper under each, and one **Not sorted yet** group for the cards in no set. Over an open card is its row as small pictures, and under that row one more for each set the card opens. Tap any picture to open that card: the rows below become its own, the rows above stay, so you can go on down or jump back at any level. A small arrow marks a card with more under it, and when there are many rows they scroll, so the card keeps most of the screen. The map button beside the rows shows every card of the web at once. On the Mac, right-click a card and choose **Sets Under This Card** to set it up by hand.
- **Tell your assistant what to change about a whole web of cards.** Three new MCP tools: `get_concept_web` reads a web from the top down, `edit_concept_web` makes any number of changes to it in one go, or previews them, and `undo_concept_web` takes a change back. The chat inside ForeverLM on the Mac has them too. `save_concept_set` takes `opens_from`.
- **Running code in a chat works with a Homebrew or python.org Python.** On a Mac without uv, every script stopped with "Operation not permitted" before it started.
- **A crash while syncing is fixed, on the Mac, iPhone and iPad.** When iCloud asked ForeverLM to slow down, the app could quit by itself a moment later, as it sent the changes that had been waiting. It now sends them without quitting.
- **Claude no longer imports whole chats into ForeverLM.** Anthropic's directory does not list connectors that extract chat history, so the tool is gone from Claude; other assistants keep it. A review you hold in Claude through ForeverLM is still saved. Claude also asks before it deletes a Goal.
- **Change your library from your phone while your Mac sleeps.** With [always-on access](/setup-mcp) connected, Claude, ChatGPT and other assistants can now add, edit, move and delete in your library with every Mac closed: sources and their days on the Schedule, highlights, ideas, notebooks with their notes, open questions and collections, Goals, Board cards, pages with their comments, daily notes, chats, study cards, courses, Canvases, sites and concept cards, scheduled tasks, settings, and what a team shares. Before, most changes waited for a Mac. The changes are saved to your iCloud library and reach your devices as they sync. When always-on access is not connected, the assistant now says so and gives the link to connect it, instead of saying that the tool runs only on the Mac. Making pictures, audio and video, and importing files from a Mac, still need ForeverLM open on a Mac.
- **Your assistant can write a whole course while your Mac sleeps.** With always-on access, `create_course` takes `modules`, and saves each with its lesson, readings and exercises in one call. Ask for a course or a report with no Mac awake and the assistant is told how to write it from your sources itself, or can leave it for ForeverLM on your Mac with `queue_for_mac`.
- **Search by meaning can work while your Mac sleeps.** It is off until you ask for it: `prepare_index` on `search_sources_semantic` makes a search index of your sources' text on ForeverLM's server, and `prepare_index: false` removes it. Without it, assistants search by meaning only while your Mac is awake.
- **Assistants can save files by web address.** `save_site` and `save_animation` take a `url` for each file, and `save_image` takes `image_url`, so a card's pictures no longer have to pass through the chat.
- **More of the Mac app is in its menus, and Escape closes every sheet.** **File** has **New Page** (⇧⌘N, now anywhere in the app), **Edit** has **Find…**, **View** has **Go To** with every place and **Swap Panes**, and **Help** opens this guide and the support page. **Pin Chat** reads **Unpin Chat** when the chat is pinned. Buttons that show only under the pointer, such as the × on something in a chat's context, are also in that row's right-click menu, and VoiceOver can press them. A book's menu has **Listen to Book**. Rename and delete questions name what they change, and their button says what it does. The × on a chat's annotations no longer disappears in dark mode. On the iPhone and iPad, a sheet you have typed in no longer closes on a swipe, the sheets that ask for a voice have a Cancel, deleting a highlight that has a note asks first, and Archive and Delete questions show their title. The Today widget opens from anywhere on it, fits the Lock Screen and follows a tinted Home Screen, and VoiceOver says what its number and the Watch's count are.
- **Easier to read and to press, on the Mac, iPhone and iPad.** Text that was too pale on a light window is darker, including orange, green and red status words, and the smallest text on the Mac is now 10 points. Small buttons on the Mac take a click over a larger area, and small iPhone buttons take a full-size touch. In Plan on the iPhone, a goal opens wherever you tap its row, not only on its words. VoiceOver reads a name for icon buttons that had none, panels fade instead of sliding when Reduce Motion is on, and a mnemonic reading follows your iPhone's text size. Menus and buttons use one style of capitals, and error messages say what went wrong in their title.
- **Every episode you play in Apple Podcasts reaches your library, with its transcript.** An episode finished on your iPhone or iPad sometimes arrived on the Mac as a play count with no date, and ForeverLM skipped it; it is now added like any other. Episodes of a show you have hidden now get Apple's transcript too, so chat and search can read them: hiding a show only tidies your lists. A transcript that failed to download, or that Apple had not made yet on the day an episode came out, is asked for again by itself.
- **Subchapters in the audiobook player.** For a chapter of a PDF book, Now Playing on the iPhone names the subchapter you are in under the chapter's title, and a **Sections** menu lists them all with the time each starts; tap one to go there. The Mac's player has the menu for chapters too. Only papers had it before.
- **Change a concept card by pointing at a piece and saying what you want.** With a card open on the Mac, rest the pointer on a shape, a label or an arrow and tell your assistant "make this bigger" or "this should say triplet", typed or by voice. The assistant learns from ForeverLM which card is open and which piece the pointer rests on (it is outlined for a moment, so you see what "this" meant), changes only that piece, and the card redraws where you left it: same tab, same toggles and scrubber, same scroll, the changed piece outlined briefly. See [Change a concept card by pointing and talking](/setup-mcp#change-a-concept-card-by-pointing-and-talking).
- **Every change to a concept card or a site can be undone.** ForeverLM keeps the card as it was before each change, up to 30 versions on the Mac that made them. Say "undo that" to your assistant, or click **Undo** in the notice that follows a change.
- **A site or concept card that changes redraws by itself.** An open card used to keep showing the old files until you reloaded it. It now takes the new ones at once, without the white flash, and keeps your place.
- **Three MCP tools for this:** `edit_site_file` replaces one part of a file by its element id or its own text, `list_site_versions` lists what was kept, and `restore_site_version` puts a version back. `get_app_context` now also names the card open in the Browser, the part under the pointer and that part's source. The chat inside ForeverLM has them too, and knows what your pointer last rested on.

## 1.2.4 (build 376) — 2026-12-23

**Highlights:**
- **A Want to Read list on the Board** for the books, papers and articles you mean to read next, in your library or not.
- **Right-click a source or a book and choose Add to Want to Read** to put it there.

- **A Want to Read list on the Board.** Beside Reach Out, **Want to Read** keeps the books, papers and articles you mean to read, in the order you drag them into, whether or not they are in your library. Right-click a source or a book in the Library and choose **Add to Want to Read** to put it there with a link that opens it. It is on the iPhone and iPad too, and an assistant can add to it. See [Board](/board#books-and-papers-you-want-to-read).

## 1.2.3 (build 375) — 2026-12-23

**Highlights:**
- **Jump to a subchapter while listening to a chapter of a PDF book.**
- **Listen skips database reference numbers** such as "(PMID 12345678)".

- **Listen no longer reads out database reference numbers,** such as "(BNID 110462)" or "(PMID 12345678)". Audio you already have keeps playing as it was made; delete its cached audio on the Mac and generate it again to hear the difference.
- **Jump to a subchapter while listening to a book.** For a chapter of a PDF book, the **Sections** menu in the Mac's player lists the subchapters with the time each starts, as it already did for papers.
- **YouTube keeps your newest likes under "Future likes only".** A video you had just liked could be skipped for hours, until YouTube's own list caught up.

## 1.2.2 (build 374) — 2026-12-21

**Highlights:**
- **Pictures put on a card you already kept now reach your iPhone.**

- **Pictures added to a card you already kept now reach the iPhone.** When you, Prof or an assistant such as ChatGPT put a drawing, a slide or a video frame on a kept card, the Mac never sent it, and the iPhone said "Picture unavailable". The Mac now sends the pictures of the card as it stands, those added before this included.

## 1.2.1 (build 373) — 2026-12-21

**Highlights:**
- **The buttons under a concept card are a clean, solid row** of evenly spaced buttons.
- **A concept card's sources are one click away,** and its links open your own copy.

- **The buttons under a concept card are easier to read.** The row that shows at the foot of an open card in Concepts on the Mac is now a solid pill with a soft shadow, so the card's own text no longer shows through it. Its buttons are one size, evenly spaced, with round highlights, and the set's name is quieter than the card's number in it ("Daily visual review  1 of 6"). The box that circling a part of a card brings up has the same surface.
- **A concept card's sources, one click away.** In Concepts on the Mac, the row at a card's foot has a **Sources** button with a count. It opens the sources the card explains, and any other source in your library that its page links, each with its picture, title and author; click one to open it in the Reader beside the card. They were rows under **⋯** before.
- **A link in a concept card opens your own copy of the source.** On the Mac, a card's link to a paper your library holds now opens it in the Reader beside the card when the card names it by its PubMed or PubMed Central address too; those used to open the web page. Rest the pointer on any link to a source in your library and its card shows over the page: its picture, its title and what kind of source it is.
- **Assistants link the real source in a concept card.** `save_animation` now tells Claude, ChatGPT, Codex and the chat inside ForeverLM to write every source a card names (the episode or paper it is drawn from, each study it cites) as its ForeverLM link, never as plain words or a web address. Its answer lists any web link to a source your library holds with the link to write instead (`library_sources_linked_by_web_address`), and says when the page links none of the card's sources.

## 1.2.0 (build 372) — 2026-12-21

**Highlights:**
- **Find and restore a missing book with your assistant.** An assistant can check the chapters of two books with the same title, separate a mixed import and bring back the one you want. Hide the other book without deleting it.
- **Edit book details from chat.** Change the title, subtitle, authors, edition, category or cover for a whole book. Your original chapters and reading history stay in place.
- **Adjust chat skills through MCP.** Ask your assistant to change or reset the instructions for tutoring, planning and courses, or choose how Prof starts a quiz.

## 1.1.22 (build 371) — 2026-12-21

**Highlights:**
- **The daily card review starts from a picture and corrects you with questions,** in Prof.
- **ChatGPT can prepare that review on a schedule,** and you take it there or in ForeverLM.
- **Rename a set of concept cards** by clicking its name.

- **Have ChatGPT prepare your daily card review, then take it there or in ForeverLM.** A scheduled task in ChatGPT (or any assistant with the ForeverLM connector) can now ready the review on its own allowance: it gives each of today's cards that needs one a picture, the source's own figure first and otherwise a drawing made with its own image generation, and keeps the pictures on the cards. It asks nothing and records nothing. Say "go" in that chat to take the review there, or open **Review cards** in Prof or **Start Review** in Memory, where the same cards and pictures wait; an answer counts once, so you can start in one and finish in the other. `get_due_cards` carries the instructions in `review_method`. The task's wording is in [Learning with MCP](/learning-with-mcp#the-daily-card-review-prepared-for-you).
- **The daily card review starts from a picture and corrects you with questions.** In Prof, **Review cards** now shows each card's picture, or a figure from its source that sets the question without giving the answer away, before it asks. Your first answer is the one recorded. After a miss Prof asks a narrower question about the part of the picture that settles it, a second if needed, and only then tells you; the cards you missed come back once from another angle before the review ends, unrecorded, and it closes with a short map of how today went. A card you missed that had no picture of its answer gets one, kept on the card: the source's own figure when there is one, otherwise a new drawing on your image model, at most three a review. "Just tell me", "harder" and "easier" work throughout.
- **Prof teaches picture first.** Its own method, on the Mac and the iPhone, now opens on a figure when the idea has a shape, has you explain before it does, and keeps a Socratic tutor's rules after that: one question a message, a narrower question on a miss, the answer only after two, no praise for its own sake. In Settings it is **Picture first, you explain, then Socratic questions**; the Jane Street Socratic tutor is still the other choice for lessons.
- **The same card review in ChatGPT, Claude or Codex.** `get_due_cards` now carries `review_method`, the one text Prof itself reads there, so an assistant outside the app asks your cards the same way. It draws a missed card's picture with its own image generation and keeps it on the card with `save_image` and `update_card`, so nothing is drawn on your ForeverLM key.
- **Rename a set of concept cards where it stands.** In Concepts on the Mac, click a set's name over its cards and type the new one: Return keeps it and Escape puts the old name back. Click the next set's name to carry on, and what you typed in the last one is kept. **Rename** in a set's menu does the same; it used to open a dialog.
- **For assistants:** a review an assistant tutors can save each answer as it happens with `record_review_exchange`, so a retry or a dropped connection loses nothing and the session can be finished without a transcript. `update_card` says that editing a kept card keeps its schedule (only `start_over` resets it), and the image fields say what the Mac accepts.

## 1.1.21 (build 370) — 2026-12-21

**Highlights:**
- **A concept card takes the whole pane,** with its buttons in one faint row that shows when the pointer is at the foot and everything else under **⋯**.
- **Delete concept cards as you go,** with the trash button or ⌘⌫, and **Undo**.
- **Sources for Concepts in a table** you can sort, search and select several rows in; a book is one row.

- **A concept card takes the whole pane.** Open a card in Concepts on the Mac and it fills the pane: the head, the filter row, the title line and the chips under the card are gone from this view. A small "3 of 182" rests at the foot; move the pointer there and it becomes one row of buttons: the arrows, the thumbs, **Circle**, **Request**, the trash and **⋯**. Everything else is under **⋯**: **All Cards** (back to the grid), whose cards to show, **Choose Sources…**, the sort, **Review**, the sources the card explains, the cards it is linked to, its place among its source's cards and the card's own menu.
- **Delete concept cards as you go.** The trash button on an open card, or ⌘⌫, moves it to Trash without asking and shows the next card. **Undo** in the notice that follows, or **Restore** in Trash, brings it back.
- **Pick the sources for Concepts from a table.** **Source** used to open a short list in a popover. It now opens a table of the sources that have cards, with **Source**, **Kind**, **Cards** and **Newest Card** columns and a search field: click a heading to sort, and the rows you select are the filter, so you can show the cards of several sources at once. A book is one row that covers the cards of all its chapters. Double-click a row to show that source alone.
- **A filter never leaves you on a card it leaves out.** When you narrow Concepts and the card on screen is not among the cards that are left, the first card that is takes its place.
- **Animate a Source is gone from the top of Concepts.** An empty Concepts still offers it.
- **A paper a concept card links is imported into the library.** A card that pointed at a paper by its publisher's address opened the publisher's page in a Browser tab when the library did not hold the paper. Saving a card now finds the papers its page links (a DOI, arXiv, bioRxiv, PubMed or PubMed Central address, or a PDF) that the library lacks and imports each in the background; the save's answer names them. Cards saved before this are not gone back over.
- **A link to one figure of a paper opens the paper at that figure.** A publisher's page for a single figure (Nature's `/figures/2`, PubMed Central's figure pages) read as a paper of its own, so it never matched a paper the library held. It now names the paper, and a web link the library answers to opens the Reader at the figure or the passage it points at.
- **For assistants:** `save_animation` says to import a paper first and link it as a source, and `list_notebooks` describes itself by title and ID with `include_completed` for finished and archived notebooks.

## 1.1.20 (build 369) — 2026-12-20

**Highlights:**
- **Sets of concept cards.** Cards that teach one subject can be kept together in an order of their own, whatever sources they came from, and gone through one at a time. An assistant can file cards into sets with `save_concept_set`.
- **One card at a time in Concepts,** with the card's words, its sources and a strip of the cards beside it; a card opens there from anywhere, and can be changed there by pointing at a piece.
- **Fixed: a hang when a tab went behind another** while the Browser held the keyboard.

- **Sets of concept cards.** Cards that teach one subject can be kept together in an order of their own, whatever papers or talks they came from. Right-click a card in Concepts (or several chosen cards) and choose **Add to Set**, then a set or **New Set…**. Concepts lists each set under its name, its cards numbered in order, ahead of the cards in no set, and going through the cards one at a time follows that order, with the set's name and **3 of 14** over the card and the set's cards as the strip of pictures under it. A set's heading has **Go Through One by One**, **Rename Set…**, **Move Earlier**, **Move Later** and **Delete Set** (the cards stay, and the notice has **Undo**). Sets follow your account. On the Mac for now; the iPhone and iPad list the cards without the sets.
- **An assistant can file cards into sets.** A new MCP tool, `save_concept_set`, makes a set from a name and the cards in order, and renames, reorders, refills or deletes one. Ask your assistant to "put these cards in the order I should learn them" and they arrive in Concepts under their own headings, where an assistant used to write a Page of links. `list_animations` now says which set each card is in and lists your sets.
- **Go through your concept cards one at a time, on the Mac.** Click a card in Concepts and it takes the place of the grid: the picture, the sentence or two it was saved with, and arrows at the top that step to the card before and the card after. The ← and → keys do the same. They walk the cards as Concepts lists them, so the **Source** filter and the search decide which cards you go through, and a count ("5 of 23") says where you are. Two buttons beside the stack button switch between **Grid** and **One by One**. The thumbs, **Request** and **Circle** are on the card's line, the card's menu is under its name, and a close-up you draw with Circle takes the card's place. **Picture It First** and **Quiz** stay under the stack button.
- **A concept card names its sources.** Under the picture, each paper, talk or chapter the card explains is named: click one to open it in the Reader beside the card.
- **A source's cards as a strip of pictures.** Under an open card that shares a source with others, that source's cards are small pictures in the order they explain it, the open one outlined. Click any of them to go to it.
- **A concept card opens in Concepts from anywhere.** A link to a card, a chat's pointer to it, a notice's **Open** and a close-up you just drew all show the card in Concepts, one at a time, where a card used to open as a bare page in the Browser. Pointing at a piece and telling your assistant what to change works there: the card redraws where you left it, with the changed piece outlined, and the notice that follows has **Undo**.
- **A concept card opened in Codex or ChatGPT is no longer a bare picture.** At its address on your Mac, a card's page now carries a small caption at its foot: the sentence or two that says what the picture shows, the sources it explains (each opens in ForeverLM) and arrows to the card before and after it in its set, or among its source's cards. Click **×** to fold it away. An assistant checking its own drawing adds `?bare=1` to see the page alone.
- **Put a source's concept cards in the order you want.** Open a card that shares a source with others and click its place under the picture, **2 of 4**: **Move Earlier**, **Move Later**, **Move to Start** and **Move to End** move it among that source's cards, and **Use the Order They Were Made In** goes back. Concepts with that source picked, One by One and Quiz follow the order, and it syncs with your account. Your assistant can do the same with the new `reorder_concept_cards`, so "put the rotor card before the gradient one" is a request it can now carry out; `list_animations` with `source_id` returns the order you chose.
- **Concept cards link to each other.** A card shows the cards it builds on, leads to, works with or is a close-up of in a quiet **Linked** strip under the picture, both ways round; click one to open it. Cards made over MCP can carry their links, and the daily explainers link the cards they draw.
- **Circle part of a concept card and say what to draw next.** **Circle**, beside Select, lets you loop one or more parts of an open card and type what the new card should show. ForeverLM draws it on your chat model, quiz parts included, and files it as a close-up of the card it came from; while it draws, the work icon lists it with **Cancel**.
- **Concepts by source, in order.** In Concepts on the Mac, **Source** beside the filters narrows the cards to one paper, talk or chapter: pick it from a short searchable list of the sources that have cards. Its cards are then numbered in the order they explain it, and the stack button reviews just those, in that order. With every card listed, a source's cards stay together and in order instead of newest first.
- **A card says where it stands in its source.** An open concept card shows its place among the cards about the same source ("2 of 4") under its picture.
- **A concept card says what it shows.** The sentence or two a card was saved with now sits under its picture, on an open card and in One by One and Picture It First (after you reveal it), so a picture drawn with labels alone still makes its point. A quiz leaves it out until the parts are uncovered.
- **A link to any concept card.** **Copy Link** on a concept card (its menu on an open card, right-click in Concepts, or the link button beside the card’s name in **Request**) copies a link that names exactly that card: `https://foreverlm.com/open/site/…`. Paste it into a chat or a request to point at the card, or click it to open the card in ForeverLM. It is made on your Mac, so it works with no internet. Your assistant's site and animation tools take the link as it is.
- **Ask for a change now, have it made later.** On the Mac, **Request** on an open concept card, in a pass through cards and in Concepts keeps what you want changed, in your words, with the cards it is about. It needs no internet, so you can go through your cards on a flight and leave requests as you go; paste a card's link into a request to point at another card. With Concepts narrowed to one source, a request can be about that source's cards as a set. Requests wait in the same popover, marked **Waiting**, until an assistant connected to ForeverLM takes them, makes the changes and says what it did, which you then read there under **Done**. No chat is opened and no model runs when you write one.
- **For assistants:** `get_explainer_digest` returns the waiting requests as `change_requests`, and the new `finish_concept_request` closes one with what was changed.
- **`save_animation` keeps a card's description on an update** that passes none; changing a card's links or quiz used to drop it. `list_animations` with a `source_id` returns that source's cards in the order they were made.
- **Concepts are off the new chat's page.** A new chat on the Mac is the greeting and the box to type in again; the short list of concepts under it is gone, since Concepts is its own place in the Space.
- **Fixed: the app could hang for good when a tab went behind another** while a page in the Browser held the keyboard (build 368). A view that holds the keyboard is no longer hidden in the middle of an update.
- **A question or an alert no longer holds up the rest of the app.** While a dialog waited for an answer (a paid narration, an MCP confirmation, an error notice, Sparkle's "You're up to date"), sync, imports and scheduled work waited with it. They now carry on behind it.
- **Three lists stopped walking the whole library each time they redrew,** and the stall monitor no longer counts the Mac's sleep or an open alert as a freeze.

## 1.1.19 (build 368) — 2026-12-19

**Highlights:**
- **Home opens Prof.** Launching ForeverLM, or clicking **Home** in the icon strip, lands on today's Prof page. Prof's own row leaves the strip and Home's sidebar. **New chat** still opens a blank chat.
- **A new chat is quiet, as in the Codex app.** Just the greeting and the box to type in. Your newest concepts are a short list under it, a small picture and a title a row, with **Review** at the list's head, and **To read** follows. The large pictures that sat above the greeting are gone.
- **Change a concept card by pointing at a piece and saying what you want,** and undo any change to a card or a site.

## 1.1.18 (build 367) — 2026-12-19

**Highlights:**
- **Every concept card can quiz you.** **Review** now has **Quiz**: ForeverLM covers the parts of the picture that carry the idea, asks about each in turn, and uncovers it on **Show**, Space or a click on the cover. Grade each part **Missed**, **Partly** or **Got It** (1, 2, 3); a part you miss comes back sooner, on its own, under Memory's Review. The iPhone has **Quiz** too, in Concepts and on Home.
- **Concept cards made over MCP come with their quiz.** Asking Claude or Codex to make a concept card now marks the parts to ask about and an opening question; a lone picture gets its parts as marked regions over it.

## 1.1.17 (build 366) — 2026-12-19

**Highlights:**
- **Home leads with your concepts.** Home opens on your newest concept cards as pictures, above the greeting, with **Review** (One by One or Picture It First) and **See All**. Click a card to open it.
- **Concepts has its own row in the sidebar,** under Prof, and opens the grid of concept cards.
- **On the iPhone, Home shows your concepts too,** as pictures under the menu button. Tap one to go through them from that card, or use **Review**.

## 1.1.16 (build 365) — 2026-12-18

**Highlights:**
- **Concepts: what you add, seen first as pictures.** Animations is now Concepts, a grid of cards that each show one idea as one picture, still or moving. The daily concept cards for your new sources land here, and a picture or a video can be a card on its own.
- **Two ways through your concepts.** The stack button in Concepts offers **One by One**, each card in turn with the arrow keys, and **Picture It First**, which shows only a card's title so you can picture it before **Show** reveals it. **Not Yet** brings it round again; **Had It** moves on.
- **Prof's morning lists your new concepts,** each linked to the card.

## 1.1.15 (build 364) — 2026-12-18

**Highlights:**
- **Visual explainers for what you added, every morning.** An assistant you run yourself, such as a scheduled Codex task, can now ask ForeverLM what came into your library since yesterday, draw a mostly visual explainer for each source and save it under that source. Prof's morning lists them under **Visual explainers**.
- **Thumbs on an explainer teach the next ones.** An open animation has 👍 and 👎 beside Select, and after a thumb you can say what worked or what you'd change. Changes you ask for in a chat are kept too, and the assistant folds them into a short note of how you like explainers, which every later one follows.
- **A Reach Out list on the Board.** Beside All and Today, **Reach Out** lists the people to get in touch with, the soonest first. **Reached Out** on a person logs the day and sets the next time a week, a month or three months on.
- **A citation's papers read as rows,** each with its title, authors, a small Add to Library or Open button and a quiet DOI link, and the card is only as tall as its papers.
- **A bookseller's page is no longer filed as a book.** A web page filed as a book with fewer than 10,000 words becomes an article once its text is read, and Springer Nature's bot check is never saved as a source's title.
- **Listening with the OpenAI voice shows a price** before it starts, instead of "An estimate is unavailable".

## 1.1.14 (build 363) — 2026-12-13

**Highlights:**
- **Mac beta updates use standard app permissions.** This fixes a packaging issue that prevented smaller updates for build 362.

## 1.1.13 (build 362) — 2026-12-13

**Highlights:**
- **Add Book stays in view beside the Reader.** The Library’s import buttons now fit their labels and sit at the left edge of the list. You can still drop files on Add Book or Upload PDFs.
- **Listen from the bottom left of the Mac window.** Click the speaker to start reading aloud and open the player in the same corner.
- **Chat knows which slide or figure you’re viewing.** When you ask about a Site open in the Browser, the chat can tell which slide you’re on and which figure you’ve enlarged.

## 1.1.12 (build 361) — 2026-12-13

**Highlights:**
- **A PDF open in the Browser is added as it is.** Add to Library on a publisher's PDF (ScienceDirect's, say) keeps the PDF you are looking at: it goes to the paper you opened it from when that paper is still waiting for its PDF, or becomes a paper of its own, found by the DOI printed in it. A paper you open through to its PDF no longer needs attention afterwards, and Add to Library no longer makes a second row named after the PDF's host that searches for a PDF you already had.

- **A PDF open in the Browser is added as it is.** Add to Library on a publisher's PDF (ScienceDirect's, say) keeps the PDF you are looking at: it goes to the paper you opened it from when that paper is still waiting for its PDF, or becomes a paper of its own, found by the DOI printed in it. A paper you open through to its PDF no longer needs attention afterwards, and Add to Library no longer makes a second row named after the PDF's host that searches for a PDF you already had.
- **A reading-list link saved by its label gets its real title.** An entry Brave or Safari kept as "View article" or "Full text" is titled from the page or the paper's metadata instead.
- **No more freeze when clicking Library.** Switching away from a Browser tab that had the keyboard could hang the app for 30 seconds or more; the focus change now waits for the next moment. Several smaller stalls (artwork repair, focus in the editor and the Canvas review) are gone too.
- **ForeverLM starts and switches faster with a smaller preferences file.** A cleanup that never actually removed old window positions now does.
- **MCP clients get answers while the library is saving.** Source reads and status no longer wait behind a long library write.

## 1.1.11 (build 360) — 2026-12-12

**Highlights:**
- **A source's title in the Reader can be selected and copied.** Drag across the title at the top of the Reader, or double-click a word, then press ⌘C. To drag the source into a chat, drag the small icon in front of the title (or the grip that shows while a chat is open).

- **A source's title in the Reader can be selected and copied.** Drag across the title at the top of the Reader, or double-click a word, then press ⌘C. To drag the source into a chat, drag the small icon in front of the title (or the grip that shows while a chat is open).
- **Figures and animations play on the Canvas.** A figure card from a site now runs where it sits, a live frame of just that element that moves and scales with the Canvas; click the card to use its buttons and sliders.
- **A site's card in Space shows its picture at once.** A site saved or changed by an agent is photographed as soon as it is saved, and a re-saved site keeps its last picture until the new one is ready, where both used to show a globe for a few seconds.
- **Large meeting recordings reach MCP clients.** A Drive recording too big to send is downloaded once to this Mac, and the tool returns the local file to play or transcribe.

## 1.1.10 (build 359) — 2026-12-11

**Highlights:**
- **ForeverLM links open the app directly.** A `foreverlm.com/open/…` link clicked in the ChatGPT or Claude app, Mail or another Mac app now opens ForeverLM straight away, without a browser tab in between. Clicked in a browser, the page that hands the link on now closes its own tab.

- **ForeverLM links open the app directly.** A `foreverlm.com/open/…` link clicked in the ChatGPT or Claude app, Mail or another Mac app now opens ForeverLM straight away, without a browser tab in between. Clicked in a browser, the page that hands the link on now closes its own tab.

## 1.1.9 (build 358) — 2026-12-11

**Highlights:**
- **A site's pictures open over the page.** A link to one of a site's own pictures shows it in a popup over the page, where it used to open a tab; click or press Esc to close it.

- **A site's pictures open over the page.** A link to one of a site's own pictures shows it in a popup over the page, where it used to open a tab; click or press Esc to close it.

## 1.1.8 (build 357) — 2026-12-11

**Highlights:**
- **Sites open in the Browser, as in Codex.** Click a site and it opens in a Browser tab at its own address, with back, forward and reload, and the tab it is already in comes forward. On a site made in ForeverLM, **Ask for changes** beside the address picks an element of the page for the chat, and selected words get **Add to Chat**.

- **Sites open in the Browser, as in Codex.** Click a site and it opens in a Browser tab at its own address, with back, forward and reload, and the tab it is already in comes forward. On a site made in ForeverLM, **Ask for changes** beside the address picks an element of the page for the chat, and selected words get **Add to Chat**.

## 1.1.7 (build 356) — 2026-12-11

**Highlights:**
- **A site's picture or file opened in a new window opens in ForeverLM's browser,** at the site's address on your Mac, where macOS used to ask which app should open a `foreverlm-site://` address.

- **A site's picture or file opened in a new window opens in ForeverLM's browser,** at the site's address on your Mac, where macOS used to ask which app should open a `foreverlm-site://` address.
- **Pick part of a site and talk about it.** **Select**, at the top right of a ForeverLM site, outlines the element under the pointer; click a chart, a figure or a section and choose **Add to Chat** or **Explain**. The chat gets the element, a picture of it and its HTML, so it can explain it or change it in the site's files.

## 1.1.6 (build 355) — 2026-12-11

**Highlights:**
- **Open a ForeverLM site in Codex or ChatGPT.** **Copy Link** on a site in your library now gives its address on your Mac, `http://127.0.0.1:8622/<id>/`. Paste it into the in-app browser of Codex or ChatGPT, or any browser on that Mac, and the site opens live from your library, with no copy to keep in step. The same link pasted into a connected chat names the site to edit. After saving a site, assistants hand you this link and a `foreverlm.com/open/site/<id>` link that opens the site in ForeverLM.

- **Open a ForeverLM site in Codex or ChatGPT.** **Copy Link** on a site in your library now gives its address on your Mac, `http://127.0.0.1:8622/<id>/`. Paste it into the in-app browser of Codex or ChatGPT, or any browser on that Mac, and the site opens live from your library, with no copy to keep in step. The same link pasted into a connected chat names the site to edit. After saving a site, assistants hand you this link and a `foreverlm.com/open/site/<id>` link that opens the site in ForeverLM.
- **Links from Claude and ChatGPT open ForeverLM, even at a figure.** A page an assistant makes for you can now link into your library with `https://foreverlm.com/open/source/<id>`, which opens the source in the Mac app's Reader. Before, its links were `foreverlm://` addresses, and Claude and ChatGPT don't make those clickable. Add `figure=3` (or `2b`, `S1`) to open a paper at that figure, outlined, or `page=`, `q=` or `t=` for a page, a passage or a moment. Connected assistants write these links on their own, and the same links work in sites saved in ForeverLM. See [Links back into ForeverLM](/learning-with-mcp#links-back-into-foreverlm).
- **A site added from a folder can be updated from it.** A site is a copy of the folder's files, so work on the folder afterwards did not show in ForeverLM. **Update from Folder** in the site's header menu reads the folder again and replaces the site's files; ForeverLM remembers the folder on that Mac, so later updates ask nothing. A site added before this asks for its folder once.
- **ForeverLM stays in the menu bar, so assistants can still reach your library.** Closing the last window or pressing ⌘Q used to take the MCP connection down with the app. Now ForeverLM keeps running behind an ∞ icon in the menu bar, with no Dock icon: its menu says whether assistants can reach your library, opens ForeverLM again, and quits it for good (so does ⌥⌘Q). Turn it off in **Settings → MCP → Keep ForeverLM in the menu bar**, or from any assistant, to have ⌘Q quit as before. Each Mac decides for itself.
- **Change voice mode's voice by asking.** Tell ForeverLM's assistant "use a different voice" or "switch to Cedar", on the Mac, the iPhone or in the car: it says it is switching, and a new conversation starts in the new voice and asks how it sounds. Name no voice and it takes the next one. The pick is the same one **Settings** holds.
- **Chat can work on your Mac.** It reads folders and files outside your library, a repository's git history, and GitHub through your own `gh`. It can also write files and run commands, and each change or command waits on a card that shows exactly what it will do until you choose Allow.
- **Explain This Later.** From a source's or an Idea's menu, or by asking chat: the thought is kept as an Idea, a card due tomorrow goes on the Board's To review list so Prof brings it back, and a page of working figures explaining it is drawn in the background.
- **Voice mode starts and answers sooner.** A call is placed in one request, and the assistant waits less after you stop talking, while recall still gives you time to think.
- **Hiding only tidies a list.** A hidden show or channel is no longer kept from the AI: assistants and search read it like anything else. To keep something from the AI, delete it. The "Include in search and AI" switches in Settings are gone.
- **When an episode is already in your library, the assistant names that copy,** so it can fetch its transcript instead of stopping at "already have it".

## 1.1.5 (build 354) — 2026-12-09

**Highlights:**
- **A stopped task can be cleared.** Under Running now, ✕ on a Stopped row hides it. The task stays stopped until Resume.
- **The menu bar says when assistants can reach your library.** The ∞ menu leads with MCP active beside a green dot.
- **A library site's header names it once.**
- **A permission ask is a card you drag into the list.**
- **Kilo connects from the sign-in already on this Mac.**

- **A stopped task can be cleared.** Under Running now, ✕ on a Stopped row hides it. The task stays stopped on every Mac until Resume, which Stop a Background Task still offers.
- **The menu bar says when assistants can reach your library.** The ∞ menu's first line reads MCP active beside a green dot, orange while connecting, red when it cannot, and grey when the menu bar item is off.
- **A library site's header names it once.** A site kept in the library shows back to Sites and its menu. The title is not repeated beside that menu.
- **A permission ask is a card you drag into the list.** Nudge me back on track and Read the window too open System Settings on the Device Control and Data Access list. The card goes away once the grant is on.
- **Kilo connects from the sign-in already on this Mac.** After the MCP address is added, ForeverLM grants Kilo from the app and writes the credential file Kilo reads.

## 1.1.4 (build 353) — 2026-12-09

**Highlights:**
- **ForeverLM no longer freezes while running in the menu bar.** Fixes the main-thread loop introduced in build 351 that caused the app to stop responding.

- **ForeverLM no longer freezes while running in the menu bar.** Fixes the write-back loop on the menu bar icon's visibility setting introduced in build 351 that stalled the main thread and forced a quit. Settings, ⌘Q, and ⌘-dragging the ∞ icon out of the menu bar continue to work as intended.

## 1.1.3 (build 352) — 2026-12-09

**Highlights:**
- **Prof starts a clean page every day.** Each morning's briefing and whatever you talk about with Prof stay on that day's page, and tomorrow begins fresh. Prof's header shows the day with ‹ › to step back through earlier days and **Today** to return; the iPhone's Prof has the same arrows. Earlier days never appear among your chats, and the pages Prof already had are split by day.

- **Prof starts a clean page every day.** Each morning's briefing and whatever you talk about with Prof stay on that day's page, and tomorrow begins fresh. Prof's header shows the day with ‹ › to step back through earlier days and **Today** to return; the iPhone's Prof has the same arrows. Earlier days never appear among your chats, and the pages Prof already had are split by day.
- **Prof's row has no dot.** The sidebar and the strip no longer mark Prof after the night posts its roundup.
- **One sidebar per window.** A Space sidebar shows only in a window's leading pane, never beside Home's sidebar or in a notebook's window, and the Space sidebar itself is quieter.

## 1.1.2 (build 351) — 2026-12-09

**Highlights:**
- **ForeverLM stays in the menu bar, so assistants can still reach your library.** Closing the last window or pressing ⌘Q now leaves ForeverLM running behind an ∞ icon in the menu bar; quit it from there or with ⌥⌘Q.

- **ForeverLM stays in the menu bar, so assistants can still reach your library.** Closing the last window or pressing ⌘Q used to take the MCP connection down with the app. Now ForeverLM keeps running behind an ∞ icon in the menu bar, with no Dock icon: its menu says whether assistants can reach your library, opens ForeverLM again, and quits it for good (so does ⌥⌘Q). Turn it off in **Settings → MCP → Keep ForeverLM in the menu bar**, or from any assistant, to have ⌘Q quit as before. Each Mac decides for itself.
- **A recall card can show one figure of an explainer.** An explainer saved from Claude, Codex or another assistant can lend a single figure to a card: the front asks what that figure shows, and the back plays the figure alone, live, on the Mac and the iPhone.
- **A whole folder becomes a site.** A walkthrough or explainer made of several pages, scripts and figures can be added with **Add Site from Folder…** in the Space sidebar's ••• menu, or by an assistant with `save_site`. Saving the same folder again replaces the site; a folder with no start page gets one listing its pages.
- **A site's figures come back for review.** Figures a walkthrough marks for recall are graded on the page itself, and Memory's Review lists the ones that are due under **Figures to recall**, opening the page at them.

## 1.1.1 (build 350) — 2026-12-06

**Highlights:**
- **Prof's morning briefing is easier to read.** Each part (what is new, today, what is worth explaining, your cards) sits in its own soft card. **Explain** is a button at the right of every source, with Prof's reason under the title; the day's times line up; and **Start my morning** is the one filled button among the actions.

- **Prof's morning briefing is easier to read.** Each part (what is new, today, what is worth explaining, your cards) sits in its own soft card. **Explain** is a button at the right of every source, with Prof's reason under the title; the day's times line up; and **Start my morning** is the one filled button among the actions.

## 1.1.0 (build 349) — 2026-12-06

**Highlights:**
- **Prof's briefing is interactive.** Paper titles open their saved sources. Long sections show three entries with **Show more**, and **Explain**, **Plan today**, **Review cards** and **Check new cards** prepare a message in the composer for you to send.
- **Read Prof without an AI key.** Opening the briefing or a saved chat makes no AI request. Sending a reply still uses your configured model and key.
- **The selected paper stays attached.** Explain carries the exact source into the conversation, including when continuing on your iPhone.

## 1.0.30 (build 348) — 2026-12-06

**Highlights:**
- **The morning's explanation is Prof's.**

- **The morning's explanation is Prof's.** The morning reminder now opens Prof, and Memory's button is **Explain One With Prof**: the pick to explain from memory waits in Prof's thread, and no "This morning: …" chat of its own is made in your chats any more.

## 1.0.29 (build 347) — 2026-12-06

**Highlights:**
- **Prof reopens the same conversation.** Opening Prof again, including a briefing prepared overnight, keeps the saved messages and progress instead of failing with a duplicate-session error.
- **Reviews and course quizzes keep their place.** Starting an existing review resumes its saved conversation and quiz progress.

## 1.0.28 (build 346) — 2026-12-06

**Highlights:**
- **Run Prof's morning in Codex, Claude or ChatGPT, on that assistant's credits.**

- **Run Prof's morning in Codex, Claude or ChatGPT, on that assistant's credits.** Say "good morning" to an assistant connected to ForeverLM and it runs the same morning as Prof, with Prof's own instructions and your saved learning style: the day's roundup, the cards from what came into your library (drafted there and saved to To Check), the day onto your calendar, then your review. To leave the work to that assistant, turn off **Prof drafts cards at night** and **Prof's nightly note**, so ForeverLM spends nothing on the morning itself.

## 1.0.27 (build 345) — 2026-12-06

**Highlights:**
- **Your morning is one conversation with Prof.**
- **Prof teaches the way you learn.**
- **Stop any background task, any time.**

- **Your morning is one conversation with Prof.** In the night Prof drafts cards from what came into your library, the sources your Goals draw on first, and posts a roundup: what came in and the cards it drafted, today's calendar and this week's deliverables, what is worth explaining, the chats and Board cards you left open, and the cards due. Say "go" and it takes you through it one step at a time: keep, change or skip the new cards, plan the day onto your calendar, then your review, asked card by card in its thread. A dot on Prof's row says the roundup is waiting. The drafting has its own switch, **Settings › Learning › Chat skills › Prof drafts cards at night**.
- **Prof teaches the way you learn.** You explain an idea first, from first principles, and Prof asks the questions that let you find what is missing, with a picture whenever the idea has a shape. Tell it how you like to learn, or how a lesson went, and it keeps your words under **How you like to learn**, which every quiz follows; now and then it asks whether its way is working.
- **Prof keeps your threads from going loose.** Its daily briefing lists the chats that ended on a question you never answered and the Board cards that are due or handed back, and asks whether you want to follow up. At 3:00 it writes a short note on what it would pick up today, on the Background model, with its own switch. Prof is on the icon strip too, so a notebook window has it.
- **Stop any background task, any time.** The Running now panel ends with **Stop a Background Task**, listing every task that runs on its own whether or not it is running, and **Stop Everything**. A stopped task waits under Stopped, and **Resume All** brings several back at once.
- **Sites show one ChatGPT mark and a sign-in bar that fits.** A site sent through ChatGPT's Continue with Google, Apple or Microsoft no longer takes the sign-in page's title as its name.
- **The Books list lines up.** Each row has one trailing spot: a quiet speaker once every chapter has audio, and **Listen to Book** under the pointer.
- **Mark as Paywalled is on every paper that needs a PDF** in Papers that need attention, not only those the browser suspected.

## 1.0.26 (build 344) — 2026-12-03

**Highlights:**
- **Learn a paper one question at a time.** Type `/tutor` in chat to practice with the Jane Street Socratic tutor. It asks you to interpret figures from your library and explain your reasoning. In Settings → Learning → Chat skills, you can edit its instructions or choose it as Prof’s tutoring method.
- **Choose when to ask Prof for help.** Open Prof from New chat and set how you like to be quizzed.
- **A PDF can come in as an article.**
- **A reply comes in the way Codex's does.**
- **Listen to a book from its row in the Library.**

- **A PDF can come in as an article.** A letter, essay or report saved as a PDF is no paper and no book. The Library's **Articles** tab takes it now: its own **Upload PDFs…** button, or a drop from Finder on the tab, keeps the PDF as what the Reader shows, stores its text as the article's own, brings in the PDF's highlights, and names the title, author and year in the background.
- **A reply comes in the way Codex's does.** Words arrive on a steady clock instead of in bursts, each new line uncovering left to right behind a soft edge, and no raw `**` or `##` flashes before the text settles. Reduce Motion keeps the pacing and drops the wipe.
- **Listen to a book from its row in the Library.** Play starts where you left off, or at the book's first chapter when nothing has been played yet, with the voice, the sleep timer and the player you already use.
- **Spaces always opens its landing page.** Clicking **Spaces** in the rail — and Open Beside, ⌘P and Open in Other Window — lands on **All** every time, instead of whatever that window last showed there, the Board say.
- **A paper imported from a link is checked against the library by its title.** An import that half fails gives up a page title but never a DOI, so the same paper could land a second time. The title is compared before anything is downloaded, and the import says which paper it matched instead; a DOI saying the two are different papers always wins.
- **A pane's tabs fit the band they hang in, and keep their names.** The strip's fill ran over the Reader's first row and the Library's kinds began with no clearance under it, while the narrowest tabs had nothing left for a title and read "Pa". A tab now takes its height from the band, leaves the hang below it clear, and drops its title rather than cut it to a letter or two — the icon, the × and the tooltip still say which tab it is.
- **Agents can hand a Board card back for review.** A card moves back a column over MCP the way it does in the app, keeping its notes and its chat links.

## 1.0.25 (build 343) — 2026-11-30

**Highlights:**
- **`code` in your own chat message shows as code.**

- **`code` in your own chat message shows as code.** Words between backticks are drawn in the code face, as replies draw them, and a ```-fenced run as a small code block.

## 1.0.24 (build 342) — 2026-11-30

**Highlights:**
- **Tabs stay loaded behind each other.**
- **Chat on a card.**
- **One font everywhere.**

- **Tabs stay loaded behind each other.** Closing or switching a tab now just brings the next one forward: a Reader, a chat, the Space, the Library and every other place appear as you left them instead of loading again. A tab's × answers at once, and whatever plays in a hidden tab pauses until you come back (the Browser keeps playing, as a browser does).
- **Drag the tab in front to one half of the window to split it there.** Only the blue box for where it will land shows while you drag.
- **Chat on a card.** Once a card's answer shows, **Chat** (C) opens a chat beside the review with the card waiting under the composer; press **Quiz Me** or ask your own question. It replaces Go Deeper. **Edit Card…** is in the card's ⋯ menu at every point of its review.
- **A paper's story card opens beat by beat:** the problem, what they did, what they found, what it means, one at a time with Space or a click.
- **Make Card on a bullet in a Doc or Daily Note** starts a card from your own note, the bullet as the question and the bullets under it as the answer.
- **Delete Card in Cards to Check,** in the card's ⋯ and right-click menus; Back undoes it.
- **The chat's + menu names each open item** instead of “Add 2 Open Items”, so you can add just the one you want.
- **One font everywhere.** The serif and rounded faces on cards, Memory, the Welcome story and the EPUB reader are now the same system font as the rest of the app.
- **Every ⋯, right-click and pop-up menu draws grey rows,** not the system's blue.
- **The AI model lists no longer show tokens per second.**
- **Fixed: adding a source to a new chat flashed a working transcript** before the chip appeared.

## 1.0.23 (build 341) — 2026-11-28

**Highlights:**
- **Closing a chat tab is instant.**
- **Repeated calls of any tool fold into one row in Chat.**

- **Closing a chat tab is instant.** The chat that comes forward appears as you left it, scrolled where you were, instead of its page loading and drawing every message again. Switching between chat tabs is instant too, and a close no longer reloads your notebooks and Schedule behind it.
- **Repeated calls of any tool fold into one row in Chat.** Six “Sources you used” or three “Read page” lines read as one, with the number of calls at the right; browser steps, figure looks, failed calls and thinking keep their own rows.
- **Fixed: ForeverLM quit when an assistant listed the chats linked to a Doc** over MCP and one of those chats had a title.

## 1.0.22 (build 340) — 2026-11-28

**Highlights:**
- **Repeated source lookups share a row in Chat.** The work log groups repeated searches and source loads, shows how many calls ran, and keeps failed calls visible.

## 1.0.21 (build 339) — 2026-11-28

**Highlights:**
- **Click a Board card to open it; its time comes from your calendar.**
- **See what your scheduled tasks came up with.**

- **Click a Board card to open it.** Like a card in Trello, it opens to its title and notes, its list, a due date, its links and a Chat About This button. The status circles are gone from the cards: the column already says where a card is.
- **Time on a Board card comes from your calendar.** Open a card and click **Plan a Session** to put a block for it on the Mac's Calendar; its notes link the card. A card shows the time its past sessions add up to, and its detail lists every session. A card that names one of the quarter's objectives counts toward the quarter in **Plan**. Clicking the card's link in Calendar opens the card.
- **See what your scheduled tasks came up with.** The Tasks pane has a **Results** view: every chat a task wrote, newest first and grouped by day, with the first lines of what it found and the notebook it is in. Right-click one and choose **Add to Board** to make it a card linked to that chat.
- **Settings has a Learning group.** Day, Quick assistant, Think first and Context moved out of **Chat**, which now shows only the chat models.
- **Billing says when ForeverLM is unlocked.** A paid or comped account now sees a green “ForeverLM is unlocked” and why. While your free days run, the strip shows how many are left above your avatar; click it for Billing.
- **A paper added from Browser gets its PDF from the tab** when the publisher turns the app's own download away, as medRxiv does. The Reader shows “Downloading the paper…” meanwhile, and no longer tells you to save a paper that is already in your library.

## 1.0.20 (build 338) — 2026-11-28

**Highlights:**
- **Link a Board card to chats, Pages and sources.**

- **Link a Board card to chats, Pages and sources.** Right-click a card and choose **Add Link…** to search your chats, Pages and sources and link as many as the work spans, like the links on an issue in a tracker. Each shows on the card as a chip that opens it; its menu removes it. The chat a card was taken into shows among them, and links follow the card to your other devices.
- **The Board fits half a screen.** A card holding a long web address no longer pushes To do under In progress and past the board's left edge; every card stays inside its column.

## 1.0.19 (build 337) — 2026-11-28

**Highlights:**
- **Review My Week.**

- **Review My Week.** A new button under Start Review in **Memory** opens a Feynman review whose tutor has read your whole past week first: what you read, heard and watched and for how long, the passages you marked and your notes on them, what you asked and were corrected on in your chats, the Docs you wrote, the cards you answered, and what earlier reviews asked you and how it went. It picks the ideas that mattered and the places you were confused, asks you to explain them from memory (showing a figure when one carries the idea), says in a line or two what was right and what was missing, and records each explanation with the question and the date, so next week's review starts from what held and what didn't.
- **The Listening popover is a Now Playing card.** Title and author on top, with Settings and Stop beside them; a full-width scrubber with time played and time left; then one row of plain buttons: speed, chapter skips, back and forward 15 seconds, play and pause, and the sleep timer, which steps through 5 to 60 minutes with each click. No more menus inside it.

## 1.0.18 (build 336) — 2026-11-27

**Highlights:**
- **Listening lives with the icons at the bottom left.**
- **Listen goes up to 3×.**
- **Chat looks at the figure you ask about.**

- **Chat looks at the figure you ask about.** Ask what Fig. 1d of a paper shows and Chat now reads the figure itself, cut from the paper's page, as if you had pasted a screenshot; before, it answered from a written reading of the figure and could describe things the figure does not show. The figure appears small under the step, as **Looked at Figure 1d**, in place of the outline on the paper, and it stays with the chat, so follow-up questions are answered from the picture too.
- **Write a team's Page together, live.** Everyone who can change the team now types straight into a team's Page on the Mac, the iPhone and iPad, or in the web library, at the same time: each teammate's words appear as they type, with their caret and name in their colour, and the initials of who else is on the page in its top-right corner. Undo takes back only your own typing. A member who can only read sees the page being written. What you type is sealed with a key only the team holds before it passes through ForeverLM's relay. **Edit**, **Continue Draft**, **Publish** and **Discard Draft** are gone from team Pages, and on the iPhone a team's Page is no longer read-only for members who can change the team.
- **Listening lives with the icons at the bottom left.** The player bar that ran along the foot of the window, of every window when two were open, is gone. While a source is read aloud, a speaker icon stands with the strip's bottom icons: hover it for what is playing, click it for the player, with the title (click to open the source), chapter skips, play and pause, speed, the scrubber, options and stop. The Reader's toolbar keeps its Listen control, and a Text to Speech error now shows in the window in front only.
- **Listen goes up to 3×.** The speed button in the player and **Settings → Text to Speech** now step through 2.25×, 2.5×, 2.75× and 3×, as the iPhone does.
- **Tabs are lighter, and close at once.** Every tab stands on a faint fill, the one in front darker; the icons are lighter, a chat's is one round bubble, and the × and + are thin. The + menu shows a grey row under the pointer and each place's key (⌘N, ⇧⌘L, ⌘P). Closing a tab is instant, and the chat beside it comes forward already loaded.
- **Delete a comment thread in one click.** In a Page's Comments panel, hover a thread for its trash button, or a chat row for an × that takes the chat off the page (it stays in Chats). The ticking timers beside chats and comments are gone.
- **A teammate without a source still gets somewhere.** A Page's source link now carries where the source came from on the web, so someone whose library lacks it sees a web card with **Add to Library** instead of a missing source. Pages you saved before get the addresses once, after this update.
- **Typing a Page's heading no longer brings up "Changed elsewhere".** Pausing mid-word in a page's opening heading let the automatic rename rewrite it behind the editor's back.
- **Switching tabs no longer moves the Split View divider** between two ForeverLM windows side by side.
- **Ask an assistant which of your sources are paywalled.** The new `list_paywalled_sources` tool lists every source marked paywalled with its journal, year and DOI, and a count per journal, so "how many paywalled Nature papers do I have?" has an answer.

## 1.0.17 (build 335) — 2026-11-26

**Highlights:**
- **A Board card's notes read as text.**
- **Add What's Open is in the composer's + menu.**
- **The Edit with AI panel names its model.**

- **Tab nests a list item right after another list.** In a Page, Tab at the start of a list's first item, when another list sits just above it, moves it under that list's last item, where it typed four spaces before. Shift-Tab brings it back.
- **The Edit with AI panel names its model.** Its head shows the model the edit runs on, with a chevron; click it to pick another.
- **Add What's Open is in the composer's + menu,** under Add Sources…, whenever something open is not yet in the chat. The chip above the composer is gone.
- **A Board card's notes read as text.** A source link in them shows as its title and opens the source, where the raw link showed and widened the whole To do column; click beside it to edit the notes.
- **The ForeverLM view in Codex, Claude and ChatGPT has Pages:** your Pages and Sites, newest edit first, each opening as rendered text with Chat and Open in ForeverLM.

## 1.0.16 (build 334) — 2026-11-26

**Highlights:**
- **A card can hold an argument's steps, each a card of its own.**
- **Saved articles keep their figures.**
- **Nothing pops up at the bottom of the window.**

- **A card can hold an argument's steps, each a card of its own.** Ask a chat for "a card for this paper's argument, and one for each step". In the card review, a step of the answer that has its own card shows a magnifier: click it to be asked that step now, then the argument's answer comes back for its own grade.
- **Saved articles keep their figures.** A figure a page wrote without quotes, as minified sites do, or offered at several sizes is downloaded with the article and shows in the Reader, offline too, where its alt text or a blank showed before.
- **No white line through a selection in the Reader.** Selecting again after the **Chat** bar had shown sometimes left a thin white line through the highlight where the bar had been.
- **A table on a card's back draws as a table,** with its header, aligned columns and no pipes, in To Check, the card review, the chat's saved cards and the Knowledge Map. Where a card shows as one line, its links and bold read as words, and the voice review no longer reads a link's address aloud.
- **A Page in your Space leads with ‹ and the list it is in.** Open a Page from Pages and its top line starts with **‹ Pages**; a click takes you back to the list.
- **Nothing pops up at the bottom of the window.** After you remove something, its **Undo** waits under the bell (Notifications), first in the list, for the ten seconds the removal can still be taken back, and the bell shows a dot meanwhile.
- **The Space's sidebar folds in a pane beside another.** With the Space open in the pane on the right, a sidebar toggle at that pane's top left folds the sidebar and, from the same place, brings it back.
- **In Codex, the ForeverLM view runs today's card review:** a card at a time, **Show Answer**, then **Forgot** or **Remembered**, each answer saved to your Mac. A Library row's **Chat** puts its source in the draft once, then reads **Added**.

## 1.0.15 (build 333) — 2026-11-26

**Highlights:**
- **Tabs look like Codex's.**
- **A chat sees what is open beside it only when you say so.**

- **Tabs look like Codex's.** Every tab in a pane is the same width, the open one a soft grey with dark text and the others grey, and each tab's **×** is at its right end: always on the open tab, and on the others when you point at them. A crowded pane narrows all its tabs alike.
- **A chat sees what is open beside it only when you say so.** Sources, cards, Pages and web pages open next to a chat stay out of its context until you press **Add what's open** by the composer; **Settings** › **Chat** › **Context** turns the old behaviour back on. The **in context** pill has an **×** that clears everything in it at once.
- **A card's links and bold show as links and bold,** where a back written with a figure link showed its Markdown marks. The link opens the paper at its page.
- **One article saved at two addresses becomes one source.** When two saved articles hold the same text under the same title (a publication that moved, a Substack post on its own domain), they are filed as one; when one holds a different article's text, it is read again from its own page. Your library is checked once at launch.
- **Listen no longer stops a book over one section.** When the voice model reads a section not quite word for word, that section is read again, then in halves, and the rest of the book carries on.

## 1.0.14 (build 332) — 2026-11-26

**Highlights:**
- **Articles cleared while the Mac was offline are read again at launch.**

- **Articles that were cleared while the Mac was offline are read again at launch.** The repair that re-reads articles saved as something else no longer gives up on one just because the network was down; it waits for the next launch, and fetches again the ones it had already cleared.

## 1.0.13 (build 331) — 2026-11-26

**Highlights:**
- **Every saved article opens as a page, readable offline,** never as a block of plain text.

- **Every saved article opens as a page, never a block of text.** An article that held its text but no saved page now gets one: the page is saved again for offline reading, or, when the site cannot be reached, its text is laid out with its headings, lists and paragraphs. Opening such an article shows **Saving the page…** for a moment; the rest are done in the background at launch. Its text stays searchable and in chat as before.

## 1.0.12 (build 330) — 2026-11-26

**Highlights:**
- **Articles are never saved as a bot check, a 404 or Substack's menu bar,** and the ones that were are repaired.
- **The review plan lays out the argument,** and the Feynman Technique draws when your sources have no picture.

- **The review plan lays out the argument.** As you answer, each point in a chat's review plan gets its answer underneath, settled in a sentence or three from what you said and what the tutor corrected, with a picture from the chat when one shows it. Click a point to open its answer, or choose **Show All Answers** from the plan's **⋯** menu to read the whole argument top to bottom.
- **A daily review in pictures, on a schedule.** **Tasks** › **⋯** › **Daily Visual Review…** (or the button on an empty Tasks page) opens a chat with the request typed: every morning at 8:00, a quiz on what you learned the day before, each question opening with a figure from your sources or a plain drawing of one idea, and asking you to explain it. Change the time or the wording and press Return. Any task you describe in chat can ask for pictures the same way. Each drawing is charged to your image model.
- **A picture in a chat has no buttons over it.** **Copy** and **Open beside** no longer appear when you point at a figure; right-click it for **Copy Image** and **Open Beside** instead. A picture the app drew still shows **Redraw**.
- **The Feynman Technique draws when your sources have no picture.** Every question now comes with a picture: a figure from your sources when one fits, otherwise a plain diagram of that one idea, drawn without labels that give the answer away, and shown again when the idea comes back. Each drawing is charged to your image model.
- **Ultrafast, above Fast.** Where a lab offers a tier faster than Fast on OpenRouter (OpenAI's `ultrafast` for GPT-6.2 Sol, at three times the Standard price), the chat's Speed submenu lists **Ultrafast** after Fast, priced from that tier's own endpoint, and a pick names it on the wire the way Fast does. It no longer shows among the model's hosts, where it could be pinned as if it were a standard one.
- **An article is never saved as something that is not the article.** A Substack post saved from Substack's reader is read at the post's own address, so it is no longer stored as the reader's menu bar ("Home Subscriptions Chat Activity…"); a publisher's bot check, a "not found" page or a page with almost no words is refused rather than kept as the article, and a page captured from the Reader is always the page it was captured for. Articles already saved that way are read again once at launch; one the website still refuses is cleared and shows why, and opening it lets the Reader fill it in.
- **A publisher check no longer opens a window.** When a publisher asks whether you are a robot while a paper's PDF is being fetched, a notification names the paper, and clicking it opens the article in a Browser tab, where the PDF you download attaches to the paper.
- **Open on a saved-cards row goes straight to To Check,** where the cards a chat just saved are waiting.
- **A paper you keep is one chip in a chat,** whether the chat cites the paper or its web page.

## 1.0.11 (build 329) — 2026-11-25

**Highlights:**
- **Flag a highlight to follow up,** whatever its color.
- **A book's chat can add a to-do to your Board.**

- **Flag a highlight to follow up, whatever its color.** The card under a highlight has a flag beside the bin: press it and the passage is on **To Follow Up** (the Library row's list on the Mac, **Follow Up** on the iPhone) until you take the flag off. Color no longer decides it, so blue now means **Question** rather than Follow up, and checking a passage off as followed up keeps its color. Blue and pink highlights you already had start out flagged, so nothing leaves the list. Assistants see the flag as `follow_up` on `list_source_highlights` and `search_source_highlights`, list what is flagged with `follow_up: true`, and set it with `update_source_highlight`.
- **A chat on a book, paper or notebook can add a to-do to your Board.** Ask it to add something to your board and the card lands in the Board's **To do** column, linked to what you were reading; those chats had no way to add one before. For assistants, `create_notebook_task` with no notebook named puts the task on the Board, and makes the Board first if there is none.
- **Keep is the button to press under saved cards.** When a chat reply saves cards, **Keep** (or **Keep All**) is now the dark pill on the right and **Check Cards** the quiet link beside it: keeping is the usual choice, and it was the small one.
- **Assistants can edit cards still in To Check.** `update_card` now changes a To Check card's front, back, why and pictures, and the card stays in To Check until you keep or skip it; before, it refused new words unless the card was kept.

## 1.0.10 (build 328) — 2026-11-25

**Highlights:**
- **ForeverLM is paid again:** 7 days free, then $19 once; 1.0.9's free test is over.

- **ForeverLM costs $19 again: 7 days free, then $19 once.** Build 327 made it free for a few hours as a test. The pay screen after the free days, the lock and **Settings › Billing** are back as they were in 1.0.8; the Reader, the assistant view and the merged assistant tools from 1.0.9 stay.

## 1.0.9 (build 327) — 2026-11-25

**Highlights:**
- **ForeverLM is free:** no pay screen, no free days, nothing locks.
- **The Reader shows what is saved;** the web opens in the Browser.

- **ForeverLM is free.** There is no pay screen, no free days and nothing that locks: sync, background AI and connecting an assistant always run. Settings no longer has a Billing pane; your OpenRouter key is under **API Keys**, and AI still runs on it at OpenRouter's cost with nothing added.
- **The Reader shows what is saved on your Mac, and the web opens in the Browser.** A saved article with no offline copy no longer loads the live site inside the Reader; it says **Not Available Offline** with **Open in Browser**. Links inside a saved article and citations that are not in your library open in the Browser tab, and the Reader loses its web back, zoom and download buttons.
- **The ForeverLM view inside Codex, Claude and ChatGPT is quieter.** A row no longer spills the source's text into the view; it has the ForeverLM icon to open it in the app and **Chat** to bring it into the conversation, and a notebook's sources show the same thumbnails and bylines as the Library.
- **Fewer, broader tools for assistants.** One `set_visibility` tool replaces seven hide and show tools, and `canvas_region` and `canvas_arrow` replace the six Canvas region and arrow tools (392 tools in all).
- **ForeverLM counts which assistant tools are used.** The Mac app adds up how often each MCP tool is called and sends the daily totals, with no account, device, arguments or results, so tools nobody uses can be retired. The Privacy page says so.

## 1.0.8 (build 326) — 2026-11-25

**Highlights:**
- **ForeverLM opens again:** build 325 quit at launch with a chat on screen.

- **ForeverLM opens again.** Build 325 quit at launch whenever a chat was on screen: counting what the chat's "in context" pill holds went round in a circle until the app ran out of stack. The count is now taken straight from what is open beside the chat.

## 1.0.7 (build 325) — 2026-11-25

**Highlights:**
- **The Feynman Technique counts what you highlighted,** and its tutor asks about the passages you marked.

- **The Feynman Technique counts what you highlighted.** A source you marked passages in since yesterday is listed with how many, ranks higher for each one, and is listed even after a short read. The tutor is given the passages you marked (not shown in the chat): once you have explained what you remember, it checks your explanation reaches them and asks first about one it missed. The morning's pick puts the sources you marked in first too.
- **The chat's composer says "2 sources in context"** instead of a chip per open source. What is open beside the chat is counted in the one pill; its popover lists each open item with an × to leave it out while it stays open.

## 1.0.6 (build 324) — 2026-11-25

**Highlights:**
- **The Feynman Technique lists what you actually worked on,** most time first, with your chats about each.

- **The strip's Feynman Technique lists what you actually worked on.** It ranks by time: the minutes you read, heard or watched each source since yesterday plus the chats you had about it, and names those chats beside it. It used to list whatever you opened last, so a book's Index and Contents could crowd out a paper you spent four hours on. A book's front and back matter, pages read outside the library and sources opened for under five minutes with no chat are left out, and a chapter says which book it is from.
- **Generate Audiobook from the Reader.** A book chapter's ⋯ menu, in the docked Reader and a Reader window, has **Generate Audiobook** beside Log Chapter as Listened, with the same price question and progress as the book's row in the Library.
- **"Added to Library" no longer lands in the Notifications bell:** a plain confirmation of something you just added leaves no dot. A partial failure still waits there.

## 1.0.5 (build 323) — 2026-11-24

**Highlights:**
- **The morning starts with one explanation:** Memory opens a Feynman Technique chat on one thing you read, then today's cards.
- **Feynman Technique on the icon strip,** one click to explain what you read recently.

- **The morning starts with one explanation.** Memory (and the morning reminder, which now names it) opens a Feynman Technique chat on one thing ForeverLM picks: what you read, heard or watched yesterday and have not explained yet, else a source whose cards are fading that you never explained, else one you explained before that is drying out. On the first morning of the week it may ask how yesterday's reading fits with something you explained before. **Pick something else** passes it over for a few days; **Next: today's cards** goes on to the cards. The tutor quietly notes which explanations held, so the next morning moves on. Turn it off in Settings › Memory, **Start the morning with an explanation**.
- **The Feynman Technique on what you read recently, one click away.** Pin **Feynman Technique** to the icon strip from its ⋯ menu (**Show in Sidebar**), or pick it from that menu. It opens a new chat on the papers, articles, podcasts and videos you read, heard or watched yesterday and today (the past week when those days had none), names them, and asks you to explain one from memory; then it asks about the gaps and fills them in, as the notebook's Feynman Technique does.
- **App notices wait in the Notifications bell** instead of popping up at the bottom: "Added to Library", "Hid …" and the like land in its Recent list, newest first, with a dot on the bell while unread, and keep their **Undo** or **Open** until used.
- **Cmd-Z in a Page's link field or AI field undoes that field,** where it used to take back the last edit to the page.
- **The Reader's ⋯ menu is shorter,** with 11 items where it had 22.
- **Escape or Hide Outline takes a walkthrough's figure outline down.**
- **The chat's / and @ popup fits above the composer** instead of running off the pane.
- **A message asked about a passage shows "1 annotation",** not the whole quote.
- **A ScienceDirect or Cell link finds its paper's free copy.** The app looks the DOI up from the link's article ID, so the open-access search runs, where such a paper used to be saved as a paywalled stub.

## 1.0.4 (build 322) — 2026-11-24

**Highlights:**
- **Citations in older papers open their reference,** where a PDF prints "[26]" without a link.

- **Citations in older papers open their reference.** A paper whose PDF prints "[26]" without linking it (many older journals and preprints) now shows the entry on hover or click, as linked papers always did, with **Open** or **Add to Library**. A reference list numbered in full-width brackets ("［1］") is read too.
- **Listen goes to a paper's section.** The Listen bar has a **Sections** menu with each heading and the time it starts; right-clicking a line of a paper's PDF offers **Listen from Here**.
- **"What did I learn yesterday" counts the reading too:** the sources you read, listened to or watched that day, with the minutes spent on each and what you highlighted, beside the day's chats.
- **Assistants that show ForeverLM's app can list hidden items** and attach a book or source by its own identity.

## 1.0.3 (build 321) — 2026-11-24

**Highlights:**
- **`/source` shows each paper's journal and year,** so a preprint and its published version read apart.

- **`/source` tells two versions of a paper apart.** A paper's row reads like a citation, "Brixi et al. · bioRxiv 2025" beside "Brixi et al. · Nature 2026", where the whole author list filled the line and hid the journal and year.
- **A preprint knows its journal version** even when the titles differ in spelling ("modeling" and "modelling") or a few words: Reader ⋯ ▸ Versions offers the published paper.
- **Tabs are bigger, like a browser's tab strip:** taller, with larger titles, and the × sits where the icon was.
- **Day quizzes from an assistant draw on that day's chats** as well as its sources.

## 1.0.2 (build 320) — 2026-11-24

**Highlights:**
- **The Reader starts level with the sidebar,** with no grey strip above a paper.

- **No thin grey bar above the Reader.** Under the tab strip the top bar's grey ran 6pt into the pane, so a paper's header started lower than the sidebar beside it; it now stops at the pane's edge.

## 1.0.1 (build 319) — 2026-11-23

**Highlights:**
- **"1 annotation" in the composer.** A passage you ask about shows as one chip; click it for the quote.
- **Chats on a source get their own titles.**
- **Numbered lists in Pages:** type 1. at the start of a bullet.

- **A passage you ask about sits in the chat composer as "1 annotation".** Click it to read the quote; the × still removes it.
- **A chat opened on one source gets a title of its own,** written by the model from the conversation, where it took the source's name.
- **A book's footnote card shows the whole note,** however long, where it showed only its last sentence as a title or cut it at 900 characters.
- **In a Page, typing 1. at the start of a bullet makes the list numbered, and - makes it bulleted.** Two lists back to back keep the bullet rhythm, with no blank-looking gap.
- **Setup is clearer.** The Full Disk Access page shows the System Settings list and macOS's Quit & Reopen prompt, numbered; Connect OpenRouter offers Try Again while it waits on the browser and says OpenRouter lets you use any AI model you want; the welcome story's day line is shorter.
- **The free start is 7 days again,** then $19 once.
- **NotebookLM is called Gemini Notebook** in the app's comparison pages and text.

## 1.0.0 (build 318) — 2026-11-22

**Highlights:**
- **ForeverLM 1.0.** The stable release of the Mac app.
- **Two pages side by side.** A page opens in the pane you click it in.
- **The Library zooms on its own, by pinch or ⌘= / ⌘- / ⌘0.**

- **ForeverLM 1.0.** The Mac app is now the stable release: the same app you have been betting on, with its tools, sync format and plugins held steady from here.
- **Goals live in Plan.** The Goals tab is gone from Space lists; goals, open questions and ideas follow the Plan page, and the assistant's tool descriptions say so.
- **Nested lists in a Page keep the ordinary list spacing,** and the editor and chat renderer are rebuilt on patched dependencies.
- **A page clicked in a pane opens in that pane,** so two pages can stand side by side; it used to open in whichever pane already showed Pages.
- **⌘Z and ⇧⌘Z undo and redo in a page** as you type.
- **Quoted passages sit in the chat composer as one annotations chip,** with a list popover to review or remove them, where each quote took its own row.

## 0.237.0 (build 317) — 2026-11-22

**Highlights:**
- **The Library zooms on its own, by pinch or ⌘= / ⌘- / ⌘0.**

- **The Library zooms by itself.** Pinch over the Library, or click in it and press ⌘= / ⌘- / ⌘0, and only the Library changes size; the sidebar and the other panes keep theirs.
- **Chat points at passages in line-numbered preprints, and at tables.**
- **A source's row in the Library no longer shows its card count.**
- **`browse_library` shows books and thumbnails** in the in-chat ForeverLM view.
- **Linked References leave the foot of a Page.**
- **Antigravity has an official ForeverLM plugin,** and the docs say how to connect it.

## 0.236.0 (build 316) — 2026-11-22

**Highlights:**
- **An article stuck on "Fetching content…" fetches again, and the voice panel shows the source's own picture.**

- **Screen record mode shows your first name.** The greeting and the account row read your own first name, never your surname, where they showed the made-up name "Richard".
- **The voice panel's In context card shows the source's own picture** on the Mac: a book chapter its book's cover, a paper its first page, where every source showed its type's glyph.
- **An article no longer sits on "Fetching content…" for good.** A fetch that never finished left the article marked as fetching, so opening it fetched nothing again; it now fetches, and a page fetch stops after three minutes instead of waiting on a page that never answers.

## 0.235.0 (build 315) — 2026-11-21

**Highlights:**
- **Skills are gone from the app, and a paper's failed details offer Retry.**

- **Skills are gone.** The Plugins place is the plugin directory alone, with no Skills tab; chat no longer offers `/name` or `$name` skills (ForeverLM's own `/plan` stays); and `list_skills`, `get_skill`, `save_skill` and `delete_skill` leave the MCP tools. Skills you had written are deleted with them.
- **A paper whose details could not be read offers Retry in its toast.** When Paper Metadata AI returns an answer it cannot use, or the provider fails, the toast carries the same Retry as the paper's row and runs the extraction again.
- **"Space" heads the sidebar on every Space place.** The Board showed no name there while Courses did.
- **The welcome story ends on "Learn frictionlessly."**
- **Third-Party Licenses lists WebRTC,** the framework behind voice mode.

## 0.234.0 (build 314) — 2026-11-21

**Highlights:**
- **Setup is a short run of plain questions, then a tour of the window.**

- **A tour after Setup.** When Setup finishes, a spotlight walks the window one control at a time, then an interactive demo runs on your own Library with a labelled map.
- **Setup asks one plain question a page.** Papers, PDFs, browsers, podcasts, other sources, credits and the MCP server each ask a short question with one line under the title; every optional page offers "Let's do it later", and a first Setup has no close button.
- **A new learner's chat and background work start on OpenRouter's Free Models Router.**
- **The Codex clip in Setup is re-recorded,** in a plain chat, zoomed in on the prompt and the answer.
- **'Watch the story again'** on the welcome's last page replays the animation.
- **The publisher-check banner stays away for 10 minutes after Setup.**
- **Tabs: the × stands in the icon's place, under the pointer,** and closes the tab on the first click; closing the last tab lands on Home's new chat, and a lone blank New Chat has no ×.
- **The pay screen asks once, like software used to:** 30 days free, then one payment of $19 and no subscription. An already-paid answer re-reads the account instead of showing an error.
- **Plugins show their list once every status has answered,** not row by row.
- **Podcast transcript candidates are queued in one write,** not one per episode.

## 0.233.0 (build 313) — 2026-11-20

**Highlights:**
- **Setup picks GPT-6.2 Terra for chat and the free router for background work.**

- **Setup no longer has a models page.** Models are chosen in Settings; chat starts on GPT-6.2 Terra and background work on OpenRouter's Free Models Router alone, with GLM no longer recommended.
- **Setup's credits page.** After Connect OpenRouter, a page explains which ChatGPT and Claude plans include monthly API credits and how to spend them through OpenRouter, with claim links.
- **Setup is shorter and plainer.** Full Disk Access can't be skipped and no longer explains itself, the how-it-works screen says each promise in one sentence, the browsers page lists only the browsers installed on this Mac with the real Safari icon, and the podcasts page lists only shows with something played.
- **Voice asks for the OpenAI key in place** when there is none, instead of failing.

## 0.232.0 (build 312) — 2026-11-20

**Highlights:**
- **Clear rows from Continue reading with a hover ×.**

- **Clear a row from Continue reading.** Hover a row in the Reader's Continue reading list and click the ×, or right-click it and choose Remove from Continue reading. A book's row clears all its chapters; opening the source again brings it back.
- **Thinking opens at 0s in chat.** The clock starts when the model is asked, not at the send, so a slow source prep no longer shows up as thinking time.

## 0.231.0 (build 311) — 2026-11-20

**Highlights:**
- **Click a source in the chat's / popup, and click away to close it.**

- **The / and @ popup in a chat takes mouse clicks, and a click outside closes it.** Clicking a source in the /source list now picks it, as Return does, and clicking anywhere else clears the popup, as Escape does.
- **Typing in a Page keeps up while a chat reply streams beside it.** The streaming reply no longer redraws the whole chat panel.
- **A paper behind a paywall shows a quiet orange lock and "Paywalled"** in the Library, instead of a red triangle over the raw word.
- **The X tab's failed-sync banner can be dismissed,** for when X is blocked on purpose; it stays away until that account syncs again.

## 0.230.0 (build 310) — 2026-11-19

**Highlights:**
- **One click shows a paper's PDF in its original light colors in Dark Mode.**

- **A sun button brings a paper's PDF back to its original light page in Dark Mode.** Darkening a PDF also flips the colored panels of its figures; the small button in the top corner of the reader shows the page as published, and the moon turns the dark page back on. It is the same switch as Original Page Colors in the ⋯ menu.

## 0.229.0 (build 309) — 2026-11-19

**Highlights:**
- **A paper dropped on a full chat joins it instead of vanishing.**

- **A paper dropped on a chat always joins it.** When the sources already in the chat had used all the room for full text, a dropped paper was left out without a word; it now joins and is read as the chat needs it, and the "in context" count shows it.
- **/source, /page, /doc and /site work when typed after a message,** not only at its start.
- **View in Library works as soon as a paper is added from the browser pane,** not only once its text is ready.

## 0.228.0 (build 308) — 2026-11-19

**Highlights:**
- **Chat replies drop the Sources list: the citation bubbles are the links.**

- **A chat reply no longer lists its sources underneath.** The **Sources** and **Pages** lists at the foot of a reply are gone: the citation bubbles in the text are the links, and each opens its source (at the page or moment it cites) or its web page. Hover a bubble to see which source it is.
- **A web citation is a numbered chip after its sentence,** like a library citation, and a citation written as a sentence of its own no longer doubles the period.
- **A picture in a Page has real controls:** width, placement, text wrap, move, caption and delete.
- **A message that opens with a quoted passage shows it as a quote,** not as raw > lines.
- **Your Models moves on to each family's newest release by itself.**
- **Listen skips footnotes and reads headings without their # marks,** and its progress line says why a chunk is being retried.
- **Voice card review can delete a card and undo it, go through the cards made or reviewed on a day, search by author,** and load a card's source passage when you ask about it.
- **A To read row on Home keeps its label in full;** the title gives way instead.

## 0.227.0 (build 307) — 2026-11-18

**Highlights:**
- **Remove Source leaves the card row, and the chat checks a garbled transcript against the paper.**

- **Remove Source moves into the ⋯ menu on a card to check,** off the row beside Skip and Edit, so a source-level action is no longer one tap from a card-level one.
- **The review plan chip no longer says Off plan.** It listed an on-plan request as a detour; the popover still shows the detours the plan recorded, with the way back.
- **A garbled transcript line is checked against the speaker's paper.** Before the chat tells you a transcript is garbled and guesses, it looks for the claim in a clearer source in your library and names both.

## 0.226.0 (build 306) — 2026-11-18

**Highlights:**
- **A Board card opens a chat, and chats find a book by its title.**

- **A card on the Board opens a chat.** Chat About This (the hover bubble or the context menu) starts a chat with the card's words ready, and dropping a card on an open chat adds them. The card keeps a chip that reopens the chat. The Ideas place and New > Ideas List are gone from the menus; your ideas stay.
- **The mic stays in the composer while a reply is being written.** A dictated message queues behind the reply like a typed one.
- **A saved-cards row says how its cards stand now,** reading "1 card kept" once you keep one, instead of "1 card to check".
- **A conference abstract stays a paper.** It is saved as a PDF of its page, not marked paywalled or moved to Articles.
- **Loading a source no longer opens a thumbnail banner or passage cards in the chat;** the step just says Source in context.
- **Chats with long sources answer faster:** the source text kept in view is capped at 50k tokens, and anything beyond is read when a question needs it.
- **The chat finds a book by its title.** Asking for Transformer, say, lists the book's chapters rather than only a video about it, and a source missing from the chat's own list is no longer taken to be missing from your library.
- **A PDF highlight no longer skips a ligature,** the fl in inflammation.
- **The Beta tag marks Canvases, Pages and Sites in the sidebar.**

## 0.225.0 (build 305) — 2026-11-18

**Highlights:**
- **Dictation opens at once and no longer stutters the chat.**

- **Recording and transcribing feel smooth.** The waveform shows the moment you click the mic, and the chat no longer stutters while you talk: the mic opens in the background, and only the waveform redraws as you speak.
- **A message sent while a reply is being written waits behind it.** The review plan, slash commands, Skip and the memory-review buttons now queue like the composer does, so the tutor answers the message you just sent rather than the one before it.
- **The chat no longer mistakes your message for part of its own notes.** A question sent in a long chat could be answered as if it had arrived empty.
- **A paper's PDF reaches your other Mac,** even when it sat in the old iCloud folder, and nothing writes to that folder any more.
- **Hovering a topic in the review plan no longer wraps its title.**
- **Selecting a paragraph in a reply no longer paints a bar across the page** under it.

## 0.224.0 (build 304) — 2026-11-17

**Highlights:**
- **The review plan reads more calmly and can be cleared,** and its topics are numbered once.

- **The review plan reads more calmly and can be cleared.** One colour marks the topic you are on, ticks are grey, only that topic shows its points (click another to open it, or its arrow to go there), and a bar of seven segments shows how far each topic has got. Topics are no longer numbered twice. **Clear Plan** in the plan's **⋯** menu takes it out of the chat.
- **The saved-cards deck keeps reading while it is open,** so the cards a reply just made always appear.

## 0.223.0 (build 303) — 2026-11-17

**Highlights:**
- **A quiz chat keeps its plan beside the composer,** with the path back from side questions.
- **A whole book dropped into a chat joins on demand, every chapter of it.**

- **A quiz chat keeps its plan beside the composer.** Ask a chat to quiz you on a source and its plan sits on the composer's tray as **Topic 2 of 7**: click it for every topic with its points ticked off as you answer, the open question, what was parked for later and the plans it replaced. When the chat wanders into side questions the tray says **off plan** and shows the path back; **Back to plan** asks the open question again. The tutor stops reprinting the plan as a checklist in its replies.
- **A whole book dropped into a chat joins on demand, every chapter of it.** The chat reads a chapter when a question needs it, and the "in context" pill counts them all.
- **"Added N sources to context" has an Undo** that takes them back out in one go.
- **A reading chat can narrate its book,** with a free speech model when you ask for one.
- **Settings › Voice has four tabs, one job each:** Voice Input, Transcription, Text to Speech and Voice Mode.
- **Kept cards edit in place:** a new answer, why or picture keeps the card's schedule and answers.
- **Opening a long transcript no longer beachballs;** only the turns on screen are built.
- **Selecting text in a chat leaves no white seam or strip under a line,** and the dictation meter draws crisp.
- **Underlined words and bare links in a reply show as words,** not as `<u>` or `<a>` tags.
- **Setup's OpenAI and Anthropic API credits are a button,** not a grey footnote.

## 0.222.0 (build 302) — 2026-11-16

**Highlights:**
- **A click on a tab's × closes it** even when the press reaches the tab itself.
- **Every place in the Space sidebar wears the green Beta tag.**

- **A click on a tab's × closes it** even when the press reaches the tab itself.
- **The saved-cards deck no longer keeps an empty read as its last word;** an empty read is read again.
- **Chat citations whose link text opens in lower case mid-sentence stay as plain words,** not links.
- **The OpenAI key sits with the API keys,** and its errors point you there.
- **The window's three traffic-light buttons share one row** and are put back after a resize or a change of key window or screen.
- **Every place in the Space sidebar wears the green Beta tag.**
- **A running job's row never shows its spend ceiling,** and a job that rounds to $0.00 shows no spend.
- **A call queued behind a long write answers busy after 90 seconds** instead of waiting on.
- **A source in the Library never says "To check" on its own.**

## 0.221.0 (build 301) — 2026-11-15

**Highlights:**
- **ForeverLM pays for no AI: every request runs on your own key.**
- **Voice mode and Listen's OpenAI voice run on your own OpenAI key.**
- **Voice goes through your cards, including To Check.**

- **ForeverLM pays for no AI.** There is no AI balance, comp, spending limit, covered account or family plan any more: every AI request runs on your own OpenRouter key and goes straight from your Mac to OpenRouter, never through a ForeverLM server. With no key stored, AI says so ("AI runs on your own OpenRouter key. Add it in Settings") and work that needs one waits until you add it. Assigning things to a team member stays.
- **Voice mode and Listen's OpenAI voice run on your own OpenAI key.** Voice mode says so and stops without one; add the key under Voice. The OpenAI voice for Listen (GPT Realtime 2.1 Mini) is now read on your key too, checked word for word against the text.
- **Voice goes through your cards.** Ask it to search every card you have kept, list them by topic, or go through the cards in To Check out loud, keeping, changing or skipping each by voice.
- **What you said in a voice chat is saved,** taken from OpenAI's transcript on the same call.
- **A chat can move itself into a notebook** when you ask it to.
- **Settings has an API Keys pane** holding the OpenRouter key, with the OpenAI voice key under Voice, and Voice's Dictation and Recordings & podcasts are two sections, not tabs.
- **The top tab strip is a little taller when the window is not full screen.**
- **Board cards show no row of small icons;** the due date, assignee, link and notes appear when set and are added from the card's menu.
- **Selected text in a chat no longer leaves a white stripe, and PDF highlights no longer have a darker band under each line.**
- **A chat tool call that arrives with no arguments is retried quietly,** and the log says how it arrived.
- **The saved-cards popover keeps one even margin** and is sized to its deck so nothing is cut off.

## 0.220.0 (build 300) — 2026-11-14

**Highlights:**
- **A page you add to a browser Reading List shows up at once.**
- **Chat history compaction runs on the chat's own model.**

- **A page you add to a browser Reading List shows up at once.** It is saved the moment it is found and typed afterward, so a paper no longer waits on a model call before it appears, and scrolling to the top of the Library checks the Reading Lists straight away.
- **Chat history compaction runs on the chat's own model,** at its lowest supported effort.
- **Dragging a tab to a pane's end shows the blue drop bar to the left of the + button.**
- **In the video Reader, a two-finger drag no longer scrolls the player and its controls out of the pane.**
- **A card asked for again in a chat names the stored card,** not the new draft.
- **The Library's hidden-items footer follows the list's search** and shows no second search field when expanded.

## 0.219.0 (build 299) — 2026-11-14

**Highlights:**
- **Read a paper with its citations as superscript numbers.**
- **Cards for a source start with a story card,** then a few findings.
- **The Board takes your own lists.**

- **A paper can be read as a reflowed Reading View with its citations as superscript numbers.** In the Reader's ⋯ menu, Reading View makes one from the PDF; then Show PDF / Show Reading View, Make Reading View Again and Remove Reading View.
- **Listen no longer reads a citation aloud that wraps a PDF line,** such as "(Shen et al. 2024)" split across two lines.
- **A selection in a chat reply stays selected,** and the Add to chat / More details / Ask in side chat bar never hangs over nothing; a reply's citations settle when it stops streaming rather than at the next message.
- **The day's popover is the day alone;** the week's deliverables and the quarter move to a Plan row that opens the Space's Plan place, where an open week lists what it is to deliver.
- **A source gets a story card and a few findings, not a pile of factoids.** Cards for a paper, talk or lecture start with one that asks you to tell its story, then two to four findings worth knowing on their own.
- **All Cards: delete a card from its menu,** with Undo; and By Source keeps a book's chapters together under the book's title.
- **The Board takes your own lists** beside To do, In progress and Done: add, rename, reorder and delete them, and a team shares the same columns. A long card title wraps instead of running off the card.
- **Chat beside a video carries the slide's whole talk,** everything said while the slide on screen was up, where it used to take a fixed window around the playhead.
- **Saved cards in a chat:** the button says Keep for one card and Keep All for several, and the popover has an Open in Memory button that moves the cards into the Memory pane.

## 0.218.0 (build 298) — 2026-11-12

**Highlights:**
- **A page you link to in a Page shows as its card,** and a page dragged onto a Page lands as one.
- **Source cards in a Page lose their blue check;** press the card to open it.

- **A page you link to in a Page shows as its card.** A line that is only a link to another page is now drawn like a source's card: a small page tile, the title, and under it **Page** with the notebook it is filed in. A press anywhere on it opens the page. Dragging a page onto a Page now lands it as that card on a line of its own, with a line showing where it will go, instead of a blue link pushed into the sentence beside it. Links to notebooks, Ideas and chats work the same way; a link inside a sentence or a list stays a link.
- **Press a source card in a Page and it opens, with no blue check on it.** A card whose source is in your library used to carry a filled blue check at its edge, every one of them; it is gone, and a card the library does not hold still offers Add to Library.
- **A book's card in a Page shows the book's cover,** as the Books list does, where it showed a page of the book's first chapter.
- **A paper whose title the PDF ran together gets its spaces back.** A title read as "EngineeredMetal-OrganicFrameworks…" now takes the DOI's registered title, and the paper details ask the model to restore the spaces when there is no DOI.
- **Switching between Articles and Papers no longer beachballs.** The app's own freeze sampler was holding the app for seconds; it now waits for a real stall and stops itself if it would freeze the app.

## 0.217.0 (build 297) — 2026-11-12

**Highlights:**
- **Drag a book into a Page** and it lands as the book's card.
- **Press a source card in a Page** to open the source.

- **Drag a book into a Page.** A book dragged from the Library's Books list lands as one card under the book's name, as a paper or an article does; dropped on a paragraph, the book is attached to that paragraph. Before, a book dragged over a Page did nothing.
- **Press a source card in a Page to open the source.** A press anywhere on the card (its title, picture or the line under it) opens it, where only the small check at its edge did. The second copy of the row that popped up under the pointer is gone; Option-click places the caret in the title without opening.
- **A meeting Read AI recorded wears Read AI's logo** in the Library, as a Zoom meeting wears Zoom's.

## 0.216.0 (build 296) — 2026-11-12

**Highlights:**
- **Pages:** drag cards to reorder them, and search your library from `/sources` or `@`.
- **A chat points at the paper where you already have it open**, in either window.
- **A Substack post saved two ways is one source.**

- **Drag the cards in a Page to reorder them.** A source or link on a line of its own is drawn as a card; drag one by its picture or by the line under its title and a line shows where it will land, between any two blocks. Escape puts it back, and one Undo reverses the move. Before, reordering meant cutting the line and pasting it.
- **Search your library from a Page and insert a source.** Type `/sources`, or pick **Sources** at the end of the `@` list, to open a search of your library; the sources you choose are written into the Page as cards, where the only way before was to drag one in.
- **A chat points at the paper where you already have it open.** When the chat highlights a passage or a figure of a source that is open in your other window, it points at it there. Before, it opened the source a second time beside the chat.
- **A source dragged into a Page shows as its card in any library**, with its picture and author line, where a team library's paper in a Page of My Library read "Not in this library". The gray bar a drag used to leave behind is gone.
- **A Substack post saved from Substack's reader and from its own site is one source.** Pairs already saved both ways are folded, keeping the copy from the post's own page.
- **A library search ending in an author's surname leads with the papers that hold more of what you typed**, where every paper with a co-author of that name used to come first by date.
- **A cited title written into a sentence of a chat reply keeps its words.**
- **A chat request stuck uploading is sent again** on a fresh connection after 10 seconds.

## 0.215.0 (build 295) — 2026-11-12

**Highlights:**
- **Each window is its own:** sidebars, layouts, zoom, the Reader's panels and the Canvas no longer follow another window.
- **Dictation in chat goes where the cursor is.**
- **Security fixes** from a pre-launch audit.

- **Each window is its own.** With two windows open, the sidebar toggle, list or grid, sort, folded sections, column widths, zoom, the Reader's Levels, References and Legends panels, and the Canvas and Atlas change only the window you are in. A toast, an Undo banner or the AI Usage popover shows only in the window that raised it. Each window comes back as you left it.
- **Dictation in chat goes where the cursor is**, not after the draft.
- **A reply that failed stays with its chat** when you leave and come back.
- **A meeting series scopes a search**, like a podcast show.
- **Disconnect a connected AI app** in Settings › MCP.
- **Security fixes** from a pre-launch audit: shared Docs, MCP clients and approvals, run_code, OAuth redirects, links and URL imports.

## 0.214.0 (build 294) — 2026-11-12

**Highlights:**
- **Ask voice to play a source**, and each Text to Speech model keeps its own voice.
- **30 days free, then $19 once** for the whole app.
- **Shorter chat tabs** in the top bar, and Delete Card in card review.

- **Each Text to Speech model keeps its own voice.** Pick a voice for a model in Settings › Voice › Text to Speech, switch to another model, and come back: the voice you chose is still that model's, where it used to fall back to the model's first voice.
- **The OpenAI voice shows its price.** GPT Realtime 2.1 Mini's card in Text to Speech reads "$0.6 / $20 per 1M tokens · BYOK" in place of "Included": OpenAI's price, and that it runs on ForeverLM's own OpenAI key at no charge to you.
- **Ask voice to play a source.** Say "I want to listen to this article" to the assistant, in CarPlay, on the iPhone or on the Mac, and it starts that source's narration, the audio Listen plays; a paid voice's price is said first. In CarPlay, **Talk** brings the assistant back, and it returns by itself when the narration ends.
- **ForeverLM is paid once, after 30 free days.** The first 30 days from your first sign-in are free (no card, nothing to click); after that, pay $19 once, no subscription, in Settings › Billing. Until then it all works: the Mac app, the web library, sync, Chat and every AI feature, on your own OpenRouter key. If the 30 days end unpaid, the Mac app and the web library lock and show only the way to pay, and AI on your own key and MCP stop; nothing is deleted, and paying brings everything back by itself. The iPhone and iPad apps stay open and show no price.
- **A long chat title takes less room in the top bar:** a tab shows about two words, and its tooltip the whole title.
- **Scrolling up through a reply while it streams no longer jumps you back** to the bottom.
- **Delete Card in card review**, with Undo.
- **A bookmarked X post brings its thread**, and a refetch never cuts a long post to its first 280 characters.
- **HeyGen's voice plays at its own speed** in Listen, not at half speed an octave low.
- **The app opens no network port on Wi-Fi:** every local listener binds to this Mac alone.
- **The top bar is 2 points taller in a window**, matching full screen.

## 0.213.0 (build 293) — 2026-11-11

**Highlights:**
- **Voice waits while you think**, and ignores road noise.
- **Fewer ways to hang or crash:** updates install from Sparkle's own service, and a source removed mid-fetch no longer crashes the app.
- **The first notarized build since the clean-up**, with the whole test suite run on it.

- **A source removed while its page was still loading could crash the app.** The fetch now finds its source again when the page arrives.
- **Installing an update can no longer hang the app:** Sparkle starts its installer from its own service.
- **Voice waits while you think.** A pause no longer ends your turn, and road noise is not taken for speech.
- **Web views load plain-http pages**, so sites without https can be read.
- **A page with no text no longer blames archive.ph**, and a link that serves a PDF is downloaded as one.
- **Whole-library passes are lighter on the main thread:** each address's identity key is remembered.
- **Zoom meetings wear the Zoom mark in the Library**, and Home's To read list ends in a quiet See all.
- **Setup matches the app as it is now**, with a page on using OpenAI and Anthropic credits.
- **The plugin-setup prompt you copy has its paragraph break back**, and a chat's code environment repairs itself when its folder was emptied.
- **Under the hood:** the whole Mac test suite ran on this build (8,550 tests), and a build now fails on main-thread code that waits.

## 0.212.0 (build 292) — 2026-11-11

**Highlights:**
- **Replaces build 291, which could hang** when the model list was first built.
- **Home's sidebar lists chats only**; notebooks live in the Space.

- **Build 291 could hang for good** the first time the model list was built (clicking the OpenRouter icon, opening the model picker). Fixed, and a lock can no longer wait on itself.
- **Home's sidebar lists chats only**, including the chats filed in notebooks, newest first; notebooks live in the Space.
- **To read rows on Home show the source's thumbnail**, as the Library's rows do.
- **The Memory review grid no longer prints two month names over each other** above its first columns.
- **Under the hood:** the longest storage, fetch and meeting-import functions are split into named steps, and readers wait on a fetch's end instead of polling for it.

## 0.211.0 (build 291) — 2026-11-11

**Highlights:**
- **References in a paper open where they are cited**, including name-and-year citations, and a model reads the entries the free read cannot link.
- **Read-aloud keeps one voice**, with OpenAI voices added.
- **A large internal clean-up:** typed settings, logged errors, less code.

- **A model reads the references the free read cannot link, when a paper is added.** It only says what an entry's title, authors and year are, so the catalogs can be searched again; a link still comes only from a Crossref or OpenAlex record the entry prints. One small request for a paper that has such entries, on your Background model and within your daily background limit. Turn it off with **Find unlinked references with AI** in **Settings → Background → Papers**; AI Usage › Activity links there.
- **Citations written as a name and a year open their reference.** In a paper that cites "(Belsky et al, 2022)" and links only the year (EMBO, Springer), a click on the year now shows the reference where it is cited, with its link, **Add to Library** and **Open**, as a numbered citation always did. The reference list read when a paper is added is also complete for these papers: books, single-author entries and entries after a book were merged into their neighbours or left out, and a paper that also exists as a preprint was left without a link. Every paper's list is read again once, in the background, after the update.
- **Read-aloud keeps one voice.** Fish Audio narration no longer changes speaker every few sentences, and every speech request names its speaker.
- **OpenAI voices for read-aloud** (gpt-realtime-2.1-mini), paid from ForeverLM's OpenAI credits like voice mode.
- **A chat's title names its topic from your opening message**, without waiting for the reply.
- **Closing a chat's tab no longer restarts its Thinking clock.**
- **A card's answer check judges the card's key point**, not every detail.
- **A crowded tab strip fits its pane** and never slides under ‹ ›, and an inactive tab keeps no empty slot for its ×.
- **Full Screen in a Reader's header** puts the pane alone across a full-screen window.
- **The Notifications bell has no dot**, and nothing stands in the corner of the window.
- **Settings:** Beta releases has its own line under the version, and Your Models' drag grip stands in the gutter left of the row.
- **A Zoom recording whose transcript never came is finished** instead of waiting forever.
- **Refetching a video fetches its transcript again**, and the planner's day hours follow your account to your other Mac.
- **Add YouTube Video and Add Zoom Recording say when adding failed.** Before, nothing happened.
- **Under the hood:** every setting is read through one typed list of keys, errors that used to vanish are logged or passed on, and about 6,000 lines of unused or repeated code are gone. Nothing you set or stored changes.

## 0.210.0 (build 290) — 2026-11-10

**Highlights:**
- **Sharing a page works end to end**, with Stop Sharing and Remove from My Library.
- **What you highlight on a Page shows in the chat beside it.**
- **Older versions' compatibility code is gone**, and the library drops four unused tables.

- **Sharing a page works for the people you share it with.** Share… moves the page, with its comments, into a shared space of its own in iCloud, so everyone you invite edits the one page in place. It stays in your library and appears in theirs as one of their pages. **Stop Sharing** in the page's menu brings it back to your library alone. Someone a page was shared with sees **Remove from My Library** where you see Move to Trash, and a read-only invitation opens the page read-only.
- **No grip beside a Page's blocks.** The handle that appeared to the left of the block under the pointer is gone, and with it dragging a block; the block's menu still opens with ⌥⌘/.
- **What you highlight on a Page shows in the chat beside it.**
- **The speed you pick from the chat bar carries into the next chat.**
- **Claude shows its thinking on OpenRouter.** The effort you pick reaches the model in the form OpenRouter expects.
- **A source picked with /source shows that it is in the chat**, and its popup no longer jumps.
- **A chat tool call no longer fails on a mis-shaped argument or a shortened source id.**
- **Notifications lists unread chats only**, never running ones.
- **A new window opens on the Space**, not on the last notebook.
- **The team or family library on screen syncs first**; the others follow by when this Mac last opened them.
- **Compatibility code for older versions is gone**, with about 10,000 lines nothing used. If Google Drive, YouTube or X was connected before accounts could be added one by one, connect it again once in Plugins. A quiz score recorded under a lecture's video, from before quizzes were stored, shows as not taken until you retake it.
- **Your library drops four unused tables** (schema 176). Nothing you made is in them.
- **MCP: `list_learning_goals` and `add_companion_sources` are retired.** `list_notebooks` and `list_goals`, and `add_notebook_sources` and `add_goal_sources`, do the same work.

## 0.209.0 (build 289) — 2026-11-09

**Highlights:**
- **Home lists what you saved to read**, and the Library gets **Recent**.
- **A PDF you add to a chat goes with your message** instead of becoming a paper.
- **Long papers play through** without a speech timeout.

- **Home shows what you saved to read.** An empty chat outside a notebook lists what you saved and have not finished, newest first, in place of the suggestions; each row opens in the Reader, and the foot opens the Library's new **Recent** list.
- **A PDF you add to a chat goes with your message.** Its text is attached to the next message, as a picture is, and nothing is saved as a paper. Books and text files still become sources.
- **Listening to a long paper no longer times out.** A narration request may take up to four minutes, and a timeout is never sent again, so a long section is not cut off or paid for twice.
- **Marking a failed paper paywalled reaches your other Mac.**
- **Supplementary figures are found by their own labels** ("Supp. Fig. 1", "Fig S1", "Appendix Figure S1"), so their captions open the figure.
- **Notebooks have a book icon** instead of a folder.
- **The retired first-generation sync is gone.** Its leftover tables are removed from your library (schema 175); syncing works exactly as before.

## 0.208.0 (build 288) — 2026-11-09

**Highlights:**
- **Add a PDF to a chat and the chat works with it,** whatever its family is set to in Settings.

- **A PDF or file you add to a chat is never refused as "excluded".** Dropping, uploading or picking a source in a chat adds it, even when its family is kept from AI in Settings; that switch now only keeps a family out of search, lists and discovery.
- **A chat reads and edits a source you put in it**, as Claude or Codex does with a file you hand them: its content, pictures, levels, walkthrough and highlights open, and its text and PDF can be updated, until you remove it from the chat or quit the app.

## 0.207.0 (build 287) — 2026-11-09

**Highlights:**
- **Updates get through work firewalls**: the app updates from foreverlm.com/releases/ alone.
- **The Library scrolls fast on every tab**, and **yesterday's kept cards lead today's review**.
- **Voice mode with AirPods sounds right** on the Mac.

- **Updates come from one address that work networks let through.** The app reads its updates, and downloads them, from foreverlm.com/releases/. The old releases.foreverlm.com, which company firewalls blocked, now only forwards there, so even an old install still finds this update.
- **The Library scrolls fast on every tab.** Articles, Podcasts, Books, Meetings, YouTube and X are lazy lists now, as Papers already was.
- **Cards you kept yesterday come first** in today's review, ahead of the due cards, so a heavy day no longer leaves them out.
- **Voice mode with AirPods sounds right on the Mac.** The microphone is held before the call opens, so a Bluetooth headset no longer plays the voice slow and deep.
- **On your own OpenRouter key, an OpenAI model always runs on OpenAI's endpoint**, so it spends your OpenAI credits, even before ForeverLM has read that model's endpoints.
- **A covered account sees only the models it is covered for** when picking a model.
- **Figures: a reference in running text ("fig. 6 A-C)") is no longer listed as a figure**, and replacing a supplement's PDF removes the old one.
- **Supplementary figures labelled loosely are found too**: "Supp. Fig. 1", "Fig S1", "Appendix Figure S1" and "Supplementary Data Figure 1" now count as figures, so a joined supplement that prints only these can be shown and explained. A paper is read again the next time you use it.

## 0.206.0 (build 286) — 2026-11-08

**Highlights:**
- **Voice mode is one click away and works in the background**: start it from the strip, ask it to research or write, keep talking, and hear what it found.
- **Split your chats and windows your way**: several chats in one pane, tabs that drag between windows, and the strip's icons in your own order.
- **Nudge me back on track** notices when you drift from a bout's goal, and **live meetings** are transcribed on your Mac as they happen.
- **Papers go further**: a figure mentioned in the text opens that figure, a journal's supplementary PDF joins the paper, and animations play right in the chat.

- **Production release.** Everything in the betas 0.200.0 to 0.205.0 below, now for every Mac: it is the first production build since 0.199.0 (build 279).

## 0.205.0 (build 285) — 2026-11-08

**Highlights:**
- **Nudge me back on track:** your Mac notices when you drift from a bout's goal and nudges you once.
- **Animations have a place of their own in the Space,** and play right in the chat that made them.
- **A paper takes its journal's supplementary PDF.**

- **Nudge me back on track.** Turn it on in Settings › Chat › Day: during a learning bout or a calendar block of your own, Apple Intelligence on your Mac notices when what is in front of you — any app, or a page in your browser — has drifted from the goal, nudges you once after two minutes, and logs the drift on the day as Off track. It reads the app, the window's title and the page's address through Accessibility, never the screen, and nothing leaves your Mac. **Not a Distraction** on the nudge allows that site or app for the rest of the bout or block and takes its time off the log. **Read the window too** also reads the words in the window in front, on your Mac and kept nowhere, so a chat or a music app is judged by what it shows.
- **A paper takes its supplementary file.** Choose **Add Supplementary PDF…** on a paper's right-click menu, or ask an assistant (`attach_supplementary_pdf`): the journal's supplementary PDF is added after the article's pages, so "Supplementary Fig. 2" and "Fig. S4" can be shown and explained like the paper's own figures, and search reads their captions. Nothing is billed, and the article's pages keep their numbers.
- **Animations have a place of their own in the Space,** after Sites, and an animation a chat saves plays right under the reply, with Enlarge and Open, and again when you reopen the chat.
- **The Library's Papers tab scrolls smoothly** with a large library: the list is lazy and a row's picture no longer redraws the whole list.
- **A paper opens as its PDF again** after sync, rather than as text.
- **References:** a paper by one author is labelled by that author, and papers from before DOIs link to PubMed.
- **A site behind a Cloudflare check opens again** in ForeverLM's web views.
- **Hide any icon at the bottom of the strip,** and bring it back from Show in Sidebar; the calendar icon no longer shows a dot while an event is on, and the account menu no longer repeats Settings.
- **A chat's passage or video moment opens in its own window's Reader,** never in another window.

## 0.204.0 (build 284) — 2026-11-08

**Highlights:**
- **Drag the strip's icons into your own order,** at the top and at the bottom of the left strip.
- **Links open in ForeverLM's Browser,** with Add to Library one click away.
- **A figure mentioned in a paper's text opens that figure.**

- **Links open in ForeverLM's Browser.** A web link you click in a Page, a published page or a PDF now opens as a tab of the Browser pane instead of your web browser, and **Add to Library** there saves the page to your library (the button the Reader and the Browser called Add to Sources). To send links, chat links included, to your own browser instead, choose it under Settings › Sources › **Links**.
- **Drag the strip's icons into your own order.** Every icon on the left strip moves where you drag it: Home, Spaces, Memory, Library, Plugins and the places you keep there at the top, and voice, the calendar, the bell, MCP, Settings and your account at the bottom. The order follows your account to your other Macs.
- **Settings and MCP sit on the strip.** The General pane is gone; Settings opens from the gear at the bottom left, with MCP's status beside it.
- **A figure mentioned in a paper's text opens that figure,** and a citation of several numbers shows every entry it names, across your library.
- **Chat scrolls without jumping:** every chat is one page now. A stream that never sends a byte times out and tries again, and the steps' thinking line keeps its size beside the reply.
- **Pages stay loaded behind your Space,** so coming back to one is instant.
- **A chat opening a paper beside itself opens it in its own window only.**
- **Settings › Models:** drag Your Models by a grip; the list starts maker by maker.
- **Library rows carry no read mark.**
- **"Extended Data Figure 1 was not found" on a paper that prints it.** A paper whose figure index predated Extended Data listed only its main figures, and the figure tools kept using that index. They now read an out-of-date index again, and a paper whose PDF changed, before answering.

## 0.203.0 (build 283) — 2026-11-08

**Highlights:**
- **Voice mode works things through in the background:** ask it to pull up sources and come to a conclusion, write a Page or do deep research, keep talking, and hear what it found when it is done.
- **Voice on the iPhone reaches everything** voice on the Mac does, through your Mac.

- **Voice mode does work in the background.** Ask it to pull up sources and work something through, write a Page, make cards or do deep research, and it hands the task to a chat with every tool the typed chat has while you keep talking; when the task finishes, voice tells you what it concluded. Each task is also a chat under your chats. See [Voice Mode](/voice-mode#hand-work-off).
- **Voice mode on the iPhone reaches everything the Mac's does.** Your meetings by series and day, every notebook, Page, card and past chat, audio overviews and background tasks, done by your Mac while ForeverLM is open on it.
- **Set how wide a Page's text runs by dragging its edges.** Hover the edge of the text column and drag: the column resizes live with a readout, out to the pane's edges fills it, and a double-click goes back to Standard.

## 0.202.0 (build 282) — 2026-11-08

**Highlights:**
- **Drag a tab between windows:** a chat on one display pops over to the window on the other, mid-answer too.
- **Several chats in one pane,** each its own tab you can rename.

- **Several chats in one pane, each its own tab.** In a pane with Chat, the + at the end of its tabs now offers **New Chat**: a new chat opens as another tab, and the chat you were in keeps its own tab (a reply still coming carries on). Each chat tab is named after its chat; double-click it, or right-click › **Rename…**, to rename the chat. A tab's × closes only that chat, which stays in your Chats. Split the pane to see chats side by side.
- **Gym Mode on the iPhone.** In the Reader, hold the waveform and choose **Gym Mode**: ForeverLM walks you through the paper out loud, a minute at a time, like a podcast, with the microphone off. Type a follow-up question at the bottom of the screen and it answers once the part it is saying ends, then carries on. See [Voice Mode](/voice-mode#gym-mode).
- **Voice mode on your own OpenAI key.** Paste an OpenAI API key under Settings › AI Usage › Voice mode on the Mac, or Settings › API keys on the iPhone, and voice conversations run on it: OpenAI bills you, the daily allowance no longer applies, and the key goes only to OpenAI. See [Voice Mode](/voice-mode#your-own-openai-key).
- **MCP is free.** Connecting Claude, ChatGPT, Codex or another assistant costs nothing now: no free days, no Early user deal, nothing to buy. AI in the app still runs on your own OpenRouter key at OpenRouter's cost.
- **Move a tab to your other window.** With a window on each display, drag a tab from one window's tab bar onto the other window: drop it on the tab bar to place it there, on a pane to add it as that pane's last tab, or at the far edge for a pane of its own. A chat comes over as itself, still answering if it was; the Reader brings its source and Pages its page. The window it left closes the tab.
- **Selecting across a chat reply reads as one band,** without white seams between the lines.
- **Paywalled rows in a notebook are quieter:** a row you marked paywalled shows its glyph and title only.

## 0.201.0 (build 281) — 2026-11-08

**Highlights:**
- **Voice mode finds your meetings:** ask for one by its series and day, and on the Mac it reads the rest of ForeverLM too.
- **Voice follows your AirPods** on the Mac when they become the default device mid-call.

- **An article a publisher's check blocked takes its PDF.** Get past the check in the Reader and download the PDF there (the site's own button, or **Download PDF** in the **⋯** menu), or use **Attach PDF File…** on the article's right-click menu: the PDF becomes the article's text and the Reader shows it. The article stays an article.
- **Voice mode finds meetings and reaches the rest of ForeverLM.** Ask for a meeting by its series and day ("the October 25th journal club session") and the assistant finds it, even when it hears the name slightly wrong. On the Mac it can also read your meeting series, notebooks, Pages, cards, courses, highlights, ideas and past chats. See [Voice Mode](/voice-mode#talk-to-foreverlm).
- **Chat can act on the page open in the Reader.** Ask it to click, type or read on "this page" and it works in the Reader you are looking at, with the sign-ins and checks you already passed there: for example, clicking a publisher's download button so the PDF attaches.
- **Voice mode on the Mac follows your AirPods.** Put AirPods in mid-conversation, or let them switch over from the iPhone, and the call moves to them; the status line says "Switching audio…" for a moment and the conversation carries on.
- **Meeting sessions get their names.** A meeting session that was filed under only its date is named from its files once a model can read them, the next time meetings refresh. A title you wrote is left alone.
- **Voice mode's costs say BYOK.** In AI Usage on the Mac and Usage on the iPhone, voice conversations carry the green BYOK capsule, since voice runs on its own OpenAI key. Nothing is charged to you.

## 0.200.0 (build 280) — 2026-11-08

**Highlights:**
- **Voice mode one click away:** a waveform at the bottom of the Mac's icon strip, and one in every chat that carries the chat on by voice.
- **Live meetings:** Chat → Live Meeting transcribes a call on this Mac as it happens.

- **Voice mode is one click away on the Mac:** the **waveform** at the bottom of the icon strip starts Talk to ForeverLM from any window.
- **Continue a chat by voice:** the **waveform** beside the microphone in a chat carries the chat on out loud, and what ForeverLM said comes back into the chat when you end the call. See [Voice Mode](/voice-mode#continue-a-chat-by-voice).
- **ForeverLM no longer writes review questions in the background.** The setting **Prepare review questions ahead of time** is gone; a review writes its questions when it starts.
- **Video overviews are made from papers and articles only**, as intended; talks and podcasts no longer ground them.
- **Live meetings.** **Chat → Live Meeting** transcribes a call as it happens, on this Mac, in any meeting app: you are **Me**, everyone else is **Them**. **Watch Slides…** keeps a picture of each new slide from the window you pick, and **Ask** opens a chat beside it that reads everything said and shown so far. **Stop** saves it under Meetings. Needs macOS 26. See [Live Meetings](/macos-app#live-meetings).
- **You write a source's card yourself.** **Write Card** (the Library's rows and **No Cards** list, the Reader's **⋯** menu, a notebook's Cards, the morning notification) opens the source with a blank card beside it: write the question and the answer in your own words, select the passage it stands on, and **Save Card** keeps it. **Write Cards for 10** takes you through the newest sources without cards one by one. No model writes these cards; ask a chat if you want drafts.
- **A Library row is quieter.** It shows the source's picture, title and byline, and one word at its end: its card count, or **To follow up** when passages wait and it has no card yet. Click it to see the source's cards, the passages you set aside to follow up, and **Write Card**. The flag count, the added date, **Not Worth Keeping** and **Write Card** under the pointer, and the notebook check and + on every row are gone; **Not Worth Keeping** and **Add to** / **Remove from** the notebook are on the right-click menu.
- **A voice review counts like a typed one.** When voice mode quizzes you on a source, the tutor grades each answer (had it, partly, missed) and notes what you said and what was missing; the chat shows them, the review gets a score, and the source is marked reviewed on your Schedule.
- **ForeverLM no longer drafts cards in the background unless you turn it on** (**Settings → General → Memory review → Draft cards from what you finish**).

## 0.199.0 (build 279) — 2026-11-08

**Highlights:**
- **Voice mode is back**: talk about a source, be quizzed on it, or review your cards out loud, on the Mac, the iPhone and in CarPlay.
- **Connecting an AI app always asks you first**, and code that chat runs is sealed off more tightly.
- **Fewer ways to lose work**: book edits, Keychain hiccups and paper retries no longer delete anything, and failed saves say so.

- **Production release.** Everything in the betas 0.195.0 to 0.198.0 below, now for every Mac: it is the first production build since 0.194.0 (build 274).

## 0.198.0 (build 278) — 2026-11-08

**Highlights:**
- **Review by Voice runs on voice mode** on the iPhone.
- **Connecting an AI app always asks you first**, and code that chat runs is sealed off more tightly.

- **Review by Voice runs on voice mode.** On the iPhone, **⋯** › **Review by Voice** in the card review now goes through today's cards with the realtime voice: it asks each card, judges your spoken answer, and records Remembered or Forgot. It no longer uses Apple's dictation and speech, so you can answer and interrupt naturally. See [Voice Mode](/voice-mode#review-your-cards-by-voice).
- **Connecting an AI app always asks you first.** ForeverLM no longer approves a connection on its own when the browser is on the same Mac: approve it in the app, where the match code is shown, or type your pairing code.
- **Code that chat runs is sealed off more tightly.** It reads only its own folder and its Python, and cannot start other programs or reach the network.
- **Pictures and pages that chat makes can't open links on their own.** Only ForeverLM's own page can ask to open a link, and articles you read can no longer act on the Reader's behalf.
- **Editing a book's author, subtitle, edition or kind changes only that book.** A book that had just arrived from your other devices could be deleted by an edit to another one.
- **A Keychain that can't be read for a moment no longer loses your saved keys.** ForeverLM waits until it can read them instead of starting a fresh set.
- **Retry Download on a paper keeps its text, walkthroughs and narration** until a new PDF is in hand.
- **When a save fails, ForeverLM says so** instead of showing a change it didn't keep: moving a source between lectures, removing one from a course, podcast matches, archived pages, a book's chapter titles, course quiz pictures and meeting series.
- **Organize Course leaves your order alone when the model fails**, and tells you why.
- **Scrolling a long chat is smooth:** the whole chat is now drawn as one page.

## 0.197.0 (build 277) — 2026-11-07

**Highlights:**
- **Voice mode no longer cuts itself off**: it now runs over WebRTC, which cancels the speaker's echo.
- **Card review by voice** on the iPhone and in CarPlay.

- **Voice mode no longer cuts itself off.** It now talks to OpenAI over WebRTC, as OpenAI recommends for apps. That cancels the speaker's echo, so ForeverLM no longer hears itself and stops mid-sentence, and when you do interrupt, it knows how much you heard.
- **Voice mode is all voice.** No words scroll by while it talks, and nothing but the realtime model hears you: no separate transcription.
- **Card review by voice**: ask the assistant for your review on the iPhone or in CarPlay, and it goes through today's cards out loud and records each answer.

## 0.196.0 (build 276) — 2026-11-07

**Highlights:**
- **Choose voice mode's voice**: ten voices, one pick for the Mac, the iPhone and CarPlay.
- **iCloud sync says when it fails**, and the iPhone's voice assistant knows your goals again.

- **iCloud sync says when it fails.** Settings › iCloud shows why the last sync failed and that it will try again, instead of saying it is up to date.
- **On the iPhone, Talk to ForeverLM knows your goals again,** your recent chats count toward what memory review brings up, and reviewing a chat you had works again.
- **An AI app can no longer crash ForeverLM by sending a huge number,** and a source, lecture or group it asks for that isn't there is reported to it as an error.
- **Choose voice mode's voice**: ten voices, in **Settings** -> **Voice** -> **Voice mode** on the Mac and **Settings** -> **Voice Mode** on the iPhone. One pick serves the Mac, the iPhone and CarPlay. See [Voice Mode](/voice-mode#choose-the-voice).
- **Scrolling up through a long chat no longer jumps:** its replies are measured as soon as the chat opens.
- **No Apple Intelligence badge or proofreading underlines on a selection** on macOS 27.0.1.
- **Every model the chat picker offers has a row in Settings › Chat's Your Models.**
- **Chat can open a video at the moment it is talking about** instead of failing.

## 0.195.0 (build 275) — 2026-11-07

**Highlights:**
- **Voice mode is back**: talk a paper through out loud or be quizzed on it, on the Mac (Reader ⋯) and the iPhone.
- **Talk to ForeverLM**: a voice assistant that knows your plan, calendar, goals and recent work (Chat › Talk to ForeverLM).

- **Voice mode is back.** Talk about a source out loud, or be quizzed on it, with answers in a moment and room to interrupt: the Reader's waveform on the iPhone (hold for **Quiz Me**), **Talk About It** and **Quiz Me Out Loud** in the Mac Reader's **⋯**. It runs on OpenAI's realtime voice, paid for by ForeverLM: no key needed, nothing billed to you. See [Voice Mode](/voice-mode).
- **Talk to ForeverLM, in CarPlay too.** A voice assistant that knows your quarter plan, your calendar, your Schedule, goals, notebooks and recent work, and can open any source to talk about or quiz you on. CarPlay starts it when you connect; on the iPhone it is the waveform on Home, on the Mac **Chat › Talk to ForeverLM**.
- **AI Usage lists voice conversations** with a **ForeverLM credits** capsule: what OpenAI charged ForeverLM, never billed to you.
- **Scrolling an old chat no longer jumps**, and a long reply you are reading is never scrolled past while it grows.
- **Selecting across a list in a chat** draws one clean band, without tiles beside each bullet.
- **A meeting session's header in the Reader names its series.**

## 0.194.0 (build 274) — 2026-11-07

**Highlights:**
- **Every team's papers are in My Library**, and **Your Models** is one list you keep for chat, text work and images.
- **Split anything**: up to four panes side by side, every pane a tab, a notebook beside them.
- **Plan the quarter, the week and the day** in Space › Plan, the week and day on your calendar.
- **The Library is one list** with **To Read** and **Follow up**, and highlight colors that mean something.
- **A paper's references are read and linked**, and Pages have footnotes that show their papers on hover.
- **Long chats cost far less**: sources are read as needed and from the cache.

- **Production release.** Everything in the betas 0.182.0 to 0.193.0 below, now for every Mac: it is the first production build since 0.181.0 (build 261).
- **A chat turn that fails mid-answer keeps what it had written.**

## 0.193.0 (build 273) — 2026-11-07

**Highlights:**
- **Every team's papers are in My Library**, and `/source` finds them.
- **Your Models**: one list you keep for chat, text work and images, and GPT runs on your own OpenAI key.

- **Every team's papers are in My Library.** A source a team holds is no longer the team's alone: My Library lists it, and `/source`, `@` and the Docs source picker find it, whichever library is open.
- **GPT models run on your own OpenAI key.** With an OpenAI key added to OpenRouter (Settings › Integrations), a GPT model OpenAI serves itself now always runs on OpenAI, not Azure or Amazon Bedrock, so the call uses your key instead of OpenRouter credits, as Claude already did with an Anthropic key. AI Usage flags GPT calls billed to credits the same way.
- **Every model in AI Usage shows its own key.** A row that used two models (say GPT 6.1 Terra and Opus 5.5) now puts a **BYOK** capsule beside each, so you can see which key paid for which; hover the models for each one's calls.
- **Linked References at the foot of a Page are plain links.** Each page that links here is listed once, by its title, instead of quoting every paragraph that links. Click one to open it.
- **Your Models in Settings.** Settings › Chat's Suggested and Free lists become Your Models, a list you keep, and Settings › Background has the same: one list for text work, one for images.
- **A notebook is its columns around the window's tabs.** The chat-and-slot layout is gone; the notebook's center is the window's own tabs, and Studio rows drag onto a pane.
- **The notebook column lists chats like ChatGPT,** and a source goes into the chat with a +.
- **A quarter in Plan opens to its objectives and weeks,** and a week to its days.
- **Chat no longer fails with an assistant prefill error,** and when a model declines for safety reasons the chat says so.
- **AI Usage prices more calls:** an OpenRouter call with no listed price reads its charge, and token-billed transcription and speech calls get a price. Ramp Router is gone.
- **A suggested question card shows the whole question.**
- **A type's tab menu in the Library shows what is hidden in it.**
- **Folding a meeting series folds that series only,** not the ones below it.
- **A resolved page link shows its library source.**

## 0.192.0 (build 272) — 2026-11-07

**Highlights:**
- **Four panes side by side**, and a second Browser with tabs of its own.
- **Plan a week on the calendar**; the quarter is the plan Page.

- **Up to four panes side by side**, up from three. Split a pane or drag a tab to the edge for a fourth.
- **Two browsers side by side.** In a pane showing the Browser, the split button's **Browser** (or ⌘\\) opens a second Browser beside it on the same page, with its own tabs. **Open in Browser** from a source or a chat still opens in the first Browser. Second Browsers close with their tab × and don't come back after a relaunch.
- **A week is planned on the calendar.** Only the quarter is a plan Page now (Big picture, Objectives, Strategies and habits); planning a week puts blocks on the calendar for its seven days, with the quarter's objectives beside them. Space › Plan lists a year's quarters.
- **Plan links open their Page** even before you have clicked it in Space › Plan.

## 0.191.0 (build 271) — 2026-11-07

**Highlights:**
- **Reference links follow a paper** to your other Macs.
- **Split a pane**: two sources, two or three chats, or two Pages side by side.

- **A paper's reference links follow the paper to your other Macs.** The list read from a paper's PDF, with the link each entry names, now syncs with the paper, so a link found on one Mac, by the app or by your assistant (`save_paper_references`), opens on the others too. A Mac still reads the PDF itself and only takes from the others the links it could not find; it never changes a link it already has.
- **Two sources side by side.** In a pane showing the Reader, the split button's **Reader** (or ⌘\\) opens a second Reader beside it on the same source. Drag another source from the sidebar onto it to read that one there, and you can open a third. Clicking a source anywhere still opens it in the first Reader. Second Readers close with their tab × and don't come back after a relaunch.
- **Two or three chats side by side.** In a pane showing Chat, the split button's **Chat** (or ⌘\\) opens a new chat in a pane beside it, and you can do it again for a third. Each side chat keeps its own conversation. The first Chat is still the window's: chats you open from the sidebar, **New chat** and an assistant's requests go there. A side chat's tab × closes only that chat's pane.
- **Two Pages side by side.** The split button at the right end of a pane's tabs (or **View → Split Pane Right**, ⌘\\) opens a new pane beside it. Choose **Pages** to open a second Pages pane, on the list of your pages, so two different pages stand side by side. Choose another place and it moves into the new pane. A page you open from the sidebar goes to the Pages pane you clicked in last. Other places can't be open twice in one window yet.
- **Footnotes open on a click.** In a Page and on a published page, a footnote's note is no longer printed on the page: click or tap its number to open its card with the papers it cites. Reports cite with footnotes and end without a Sources list.
- **Activity is its own tab.** Day is the calendar alone; what you read, watched and listened to is the **Activity** view.
- **Plans have a fixed shape**: a quarter starts from Big picture, Objectives, and Strategies and habits; a week shows its progress and its days. A chat reads the quarter's and the week's plan before it plans.
- **The Space's head is one row**, with no "Space" over the sidebar.

## 0.190.0 (build 270) — 2026-11-07

**Highlights:**
- **The Library is one list**, each row saying what is left: unread, passages to follow up, cards.
- **Footnotes in Pages** that show their papers on hover.

- **The Library is one list again.** The **To Read** and **Follow up** pills are gone. Each row says where its source stands instead: an unread title in black and a read one in grey, a flag with how many passages wait to be followed up (click it to list them and tick them off), and how many cards it has kept. The iPhone keeps its To Read and Follow up rows for now.
- **No big × at the end of a pane's tabs.** Each tab has its own ×, so the pane's × after the **+** is gone. Closing a pane's only tab closes the pane, as that × did.
- **A pane no longer repeats its tab's name.** The Library, Goals, Courses, Pages and the other places start with their search under their own tab.
- **Pages: citations are footnotes.** Rest the pointer on a footnote number to see the papers it cites, each with a click to open it; no source cards beside the prose and no list of sources at the end. Tables stand in the column.
- **The day's popover shows your plans.** Under today's events: this quarter's objectives, this week's big rocks and what the week says for today, each opening its Page, or Plan in Chat… when none is written yet.

## 0.189.0 (build 269) — 2026-11-07

**Highlights:**
- **Quarterly, weekly and daily planning** in Space › Plan and with /plan.
- **The sidebar stays** when you move between Home, the Space and the Library.

- **Plan a quarter, a week and a day.** Space › Plan lists your quarters and weeks; each is a Page in My Library that starts from headings for objectives, big rocks and a look back, and the Plan pill starts a planning chat for this quarter, this week or the day. **/plan quarter** and **/plan week** join /plan today and tomorrow, and the day's plan reads the week's.
- **The sidebar stays when you move between places.** Showing or hiding the sidebar is one choice now: the Space no longer opens without it when Home and the Library were showing it.
- **Notebooks have their own icon**, a folder, instead of the grid Plugins uses.
- **Places kept on the icon strip sit with its other icons**, above the ⋯, with no dividing line.

## 0.188.0 (build 268) — 2026-11-07

**Highlights:**
- **Dragging a tab in the top bar drags the tab**, not the whole window.
- **Make Cards opens a chat** where you say how many cards and what for.

- **Dragging a tab in the top bar no longer moves the window.** Dragging a pane's tab, such as Library, from the top bar to the other pane moved the whole window instead; it now drags the tab. The empty top bar around the tabs still moves the window.
- **Make Cards opens a chat.** The Make Cards sheet (Auto · 10 · 20 · 40, Focus, a price line) is gone: Make Cards, in the Reader, a notebook's Studio and the Library, opens a new chat on those sources with "Make cards from …" typed for you, and you say how many and what for there.

## 0.187.0 (build 267) — 2026-11-07

**Highlights:**
- **A Follow up list across the library**, on the Mac and the iPhone: every mark you set aside to follow up or doubt.
- **To Read**: one list of what you saved and have not finished.
- **Highlight colors now steer the AI**, so Follow up marks are not lost.

- **A Follow up list across the library.** On the Mac the Library gains **Follow up** beside **All** and **To Read**: every passage marked blue (Follow up) or pink (Doubt), newest first under Today, Yesterday, This Week and Earlier, with how many wait. A click opens the source in the Reader with the highlight's card; the hover check or **Followed Up** in the row menu returns the mark to Remember and takes it off the list, and **Color** picks any other. Marks on hidden or archived sources stay out. On the iPhone it is the **Follow up** row under To Read on Home, with a swipe for Followed Up. Neither Reader scrolls to the passage from the list yet; the Mac opens the highlight's card.
- **Highlight colors now steer the AI, so Follow up marks are not lost.** Idea extraction, flashcard drafting and the review planner are told what each color means. Marks you set aside to follow up (blue) or doubt (pink) come first in what a review reads, so the cap on marks never drops them. A card is drafted from one only when the source answers it. Ask a chat what you need to follow up on, or what you doubt, and it looks across the whole library (`search_source_highlights` takes a `color`). Chats also say which of a source's marks are still open when they list them.
- **To Read: one list of what you saved and have not finished.** On the Mac the Library gains a **To Read** scope beside **All**, and on the iPhone Home has a **To Read** row under Library: articles, papers and X posts you saved and have not read, newest saved first under Today, Yesterday, This Week and Earlier. A row opens the source; the hover check, the row menu or a swipe marks it read and it leaves the list. Podcasts, YouTube, books, courses and meetings stay out. The web library has no To Read yet.
- **iPhone list rows lose the bulb, and an offline fetch reads as offline.** X posts keep their & < > characters instead of showing R&amp;D.

## 0.186.0 (build 266) — 2026-11-04

**Highlights:**
- **A paper's references are read and linked** when it is added, and a citation of a range shows every paper in it.
- **Highlight colors mean something**: Remember, Key idea, Follow up, Doubt, Connect.
- **Every pane is a tab**, and a notebook opens beside your panes.

- **A paper's references are read and linked when it is added.** Each paper's reference list is read from its PDF in the background, free and with no AI model, and every entry is given the link of the paper it names: the DOI or address it prints, or a Crossref or OpenAlex record whose title and year it prints. Papers already in the library are read once after the update. Find Cited Papers now lists the linked papers directly, with the link ready to add, and asks the AI model only about entries no link was found for. An assistant can read the list and save links it found (`get_paper_references`, `resolve_paper_references`, `save_paper_references`).
- **A citation of a range shows every paper in it.** Clicking "5–7" (or "11,12", or "1,3–5") in a paper's text opens the reference card on entries 5, 6 and 7, one after another, not only the numbers the PDF happens to link.
- **A citation still opens under a highlight.** A highlight over a sentence no longer swallows the click, the hover or the press on a citation inside it: the reference card opens, and the rest of the highlight still opens the highlight.
- **Highlight the words of a reference in its card.** Select words in the card and pick a colour; the same words are highlighted in the paper's reference list, and show again the next time the card opens. Each entry in the card now has its own Open or Add to Library, and the DOI or link the entry carries, as a line under its words.
- **Highlight colors mean something.** The five markers are now Remember (yellow), Key idea (green), Follow up (blue), Doubt (pink) and Connect (purple): point at a color on a highlight's card to see its meaning, and the highlights list gains a filter to show one meaning at a time. Assistants choose colors by the same names over MCP, and a highlight they list says its meaning.
- **A paper's page number moved to the foot of its pages.** The Reader's title is one line again; a small "2 / 33" pill shows over the pages when the page changes and fades, and pressing it asks for a page.
- **Rotate a page of a paper.** **Rotate Page Right** (⌘R) and **Rotate Page Left** (⌘L), in the Reader's **⋯** and a page's right-click menu, turn a single sideways or upside-down page. It is remembered for that paper and follows your account; the PDF in your library is not changed.
- **A Page shows its name once.** A Page whose text opens with a `#` heading is named by it: a title an assistant wrote in other words ("Notes — day one" over "# Notes: day one") no longer draws as a small title line above the big heading. The title takes the heading's words when the Page opens or is saved, and renaming the Page rewrites the heading.
- **A source you link to a passage is a footnote.** Dropping a source on the words, or choosing it under Add sources, puts a footnote number after the passage, with the source's title linked to it at the foot of the Page. The passage still stands on the source for Chat.
- **Video, notes and chat can all stand side by side in a notebook.** Splitting the document pane's tabs (drag a tab to a side, or Split Left / Split Right) now keeps the chat open as a third pane instead of hiding it: the video on the left, the notes beside it, the chat on the right. Hiding the chat with its × still gives the two documents the whole center.
- **Every pane is a tab, in the top bar, and tabs can be added.** A pane with one thing now draws its tab too, in the top bar beside the window's buttons, so it can be dragged, closed and added to: the + at the end of a pane's tabs opens Chat, Library, Memory, Browser, Pages or the Space as a new tab in it. Pressing or dragging a tab no longer moves the window; only the empty top bar beside the tabs does.
- **A notebook opens beside your panes.** From a window showing two panes or more, such as the Space beside a chat, a notebook no longer takes the whole window: its sources and Studio stand around your panes, and a source opens as a pane you can drag to a side, up to three side by side, so the video, your notes and the chat can all be on screen.
- **Download a Google Drive recording for offline viewing**: the arrow on a meeting recording keeps a copy on the Mac until you remove it, so it plays on a plane.
- **Page clicks are checked quietly, to find where a click goes to the wrong spot.** Each plain click in a Page is compared with where it was pressed; one that lands elsewhere, moves the page or meets a replacement is written to the log (category PageClicks) with numbers only, never your words. Nothing about writing changes.

## 0.185.0 (build 265) — 2026-11-02

**Highlights:**
- **Video and notes side by side in a notebook**: drag a tab to a side, or ask the chat for notes next to the video.
- **A card's answer check** is no longer stopped by the provider's content filter.

- **A notebook's video and notes can stand side by side.** Drag a tab in the document pane's strip (Video, Pages) to the left or right side, or choose Split Left or Split Right in its menu, and the two documents sit next to each other, for watching on one side and taking notes on the other. The chat steps aside while they do and comes back, with both as tabs again, from its button. Before this the drag only lit the whole pane and did nothing.
- **The chat can open a Page beside what you are watching.** Asked for "a notes panel next to this video", the chat now makes the Page and puts it on the right of the video or paper, instead of covering it with a tab.
- **A card's answer check no longer stops on a toxic-sounding subject.** Checking your answer on a card about a chemical such as CCCP came back "could not be checked" because the provider's content filter refused it. The check now asks for no thinking, as the card wording check does.
- **A long tab title fades out at the end of its tab** instead of ending in an ellipsis.
- **A source's cleanup no longer fails the whole import on one malformed check reply.** The deletion check asks again, as the plan step does, before it gives up.

## 0.184.0 (build 264) — 2026-10-30

**Highlights:**
- **Long chats on Claude cost far less**, by reading the source text and the conversation from the cache.
- **Saving a card from the chat is no longer refused** by the provider's content filter.

- **A chat on Claude reads the source text and the conversation from the cache instead of rewriting them.** Each time the chat read a passage of a source, the whole prompt was written to the cache again, so a long Feynman Technique chat paid the full price of its prompt many times over. The instructions and the source text are now cached as separate blocks, so a new passage rewrites only itself, and the conversation so far is read from the cache at the start of each turn instead of rewritten. Other models are unchanged.
- **A card the chat saves is checked without thinking.** On Claude Opus 5.5 the one-card wording check spent nearly all of its tokens thinking about the card's subject, and cards on a pathogenic mutation came back refused by the provider's content filter three times, so nothing saved. The check and the rewording now run without reasoning, which also removes about 60% of a check's cost, and a check the chat asked for runs on the chat's model alone, with no Background backups.
- **A draft card in a chat's saved-cards row is found by its own id.** The row read a draft only through the source ids its link named, so a link that no longer matched said the cards were no longer in Memory while the draft was still in the store. A deletion arriving from another device no longer removes a draft's row.

## 0.183.0 (build 263) — 2026-10-30

**Highlights:**
- **Card drafts no longer expire.**
- **Sort a notebook's sources** in 13 orders.
- **Retry a failed paper** from its notebook row.

- **A card draft no longer disappears after 14 days.** Drafts that were never kept or skipped stopped being offered a fortnight after they were drafted, and the chat told you a draft "runs out tonight". A draft now waits in To Check until you keep or skip it, and drafts that had already lapsed come back. The cards tool no longer reports an expiry.
- **A notebook's Sources column has a sort button with 13 orders.** Title, author, added, published, length, in chat, reading status, study order and more, beside Select all and beside Add sources on the Notebook page. The choice is kept on this Mac, a book stays one row, and a non-default order shows in the accent colour.
- **A paper that failed cleanup or ingestion can be retried from its row in a notebook.** The row carries a Retry button and a Retry menu item when a second try can clear the failure, turns back to a spinner, and drops the warning when it succeeds.
- **A linked Google Doc keeps Google's own title.** The header no longer draws a ForeverLM title chip beside it and Rename is gone from its menus; the stored title follows the name Google reports each time. Add to Chat in the menu is the way in when the list is hidden.

## 0.182.0 (build 262) — 2026-10-30

**Highlights:**
- **Long chats cost far less.** A chat reads a notebook's sources as it needs them, so a Feynman Technique chat sends tens of thousands of tokens a call, not hundreds of thousands.
- **A figure the chat looks at is read on the chat's own model.**
- **The Redraw button opens a dialog** with the prompt to edit and prices.

- **A chat reads a notebook's sources as it needs them, instead of carrying all of their text in every request.** The Feynman Technique loaded every ticked source in full, and a chat's source text could grow to about 400,000 tokens on a large model, so one long Feynman Technique chat sent about 334,000 tokens a call and a cold cache rewrite of it cost $2.65. The Feynman Technique now attaches the notebook as a list and reads the passages and figures it needs, the source text a chat holds is capped at 100,000 tokens, and a passage that no longer fits says so to the model instead of vanishing.
- **A figure the chat looks at is read on the chat's own model.** The chat reported that the vision model did not finish reading a figure within 45 seconds, because the reading ran on a free route that is often busy. It now runs on the model you chose for the chat when that model reads images.
- **A chat no longer says a paper is missing from your library because another paper cites it.** A notebook chat said a paper was only cited, and linked the citing paper, when the paper was in the library outside the notebook. The chat now searches the whole library by title and first author before it says one is absent, and its keyword search of a notebook stays in that notebook.
- **The Redraw button opens a dialog.** It shows the picture's prompt to edit and a model picker with each model's price, and opens at once while the prices fill in. The Redraw menus also list each image model's price beside its name.
- **An open Worked fold draws each run of tool calls as one soft card**, a check and the step on the left and what it returned on the right.
- **The blue outline on a Nature figure no longer starts under its top panels.** On Fig. 5 of the mtDNA-in-blood paper the box cut off the panel titles and the first row of plots. The page's head was read as a row of tick labels, because the figure's own rows (panel letters, titles, a legend) were each passed over as "short lines of a banner" until a wide row came. A short row now passes only when it is written text, a folio or a small mark such as Cell Press's logo. Over 21,808 library pages the head changed on 15, all of them a figure's or a table's row that had been taken for a head.

## 0.181.0 (build 261) — 2026-10-30

**Highlights:**
- **Chat can run code** (Mac): Python with numpy, pandas, matplotlib, scipy and any PyPI package, in a sandbox, with charts back in the reply.
- **A Redraw button on pictures the chat drew.**
- **A notebook's chats are one click away** in its Sources column.

- **Build 260 as a full release.** Everything in the beta, now for every Mac: chat can run code (Python in a sandbox, with charts back in the reply), a Redraw button on pictures the chat drew, and a Sources | Chats switch in a notebook's column, plus the fixes listed under 0.180.0.

## 0.180.0 (build 260) — 2026-10-30

**Highlights:**
- **Chat can run code** (Mac): Python with numpy, pandas, matplotlib, scipy and any PyPI package, in a sandbox, with charts back in the reply.
- **A Redraw button on pictures the chat drew.**
- **A notebook's chats are one click away** in its Sources column.

- **Chat can run code.** A chat answered arithmetic, statistics and chemistry from memory, and drew no chart. On the Mac it now runs Python when an answer is a matter of computing: numpy, pandas, matplotlib, scipy and sympy are ready, and it installs any other PyPI package it needs (RDKit, Biopython, scikit-learn). Each run is a step you can open to read the code and its output, a picture the script saves appears in the reply, and files it writes stay in a folder that lasts the chat. A script runs in a macOS sandbox with no network, writing only to its own folder and unable to read your Documents, iCloud Drive, library or keys; it stops after 60 seconds unless the chat asks for longer, and Stop ends it at once. The first run sets up the environment (a minute, needs a network). Mac only.
- **A picture the chat drew has a Redraw button.** Beside Copy and Open beside, a menu of image models draws it again with the one you pick, dimming the picture until the new one lands. Right-click Redraw With still works; the button shows only on pictures with a kept prompt.
- **Scrolling down to a saved-cards row no longer snaps the chat back up.** The row was rebuilt as a small spinner and grew to its deck once its cards loaded, which moved the page under your scroll. It now comes back with the cards, page and height it last showed.
- **A notebook's Sources column has a Sources | Chats switch.** The notebook's chats were reachable only from the chat header's menu. The switch under the notebook's name swaps the column to its chats: New Chat first, then the chats in the rail's order with the open one in grey, and a title filter.
- **The iPhone card review's notebook menu lists only notebooks that hold a kept card.** It offered every notebook the phone holds, mostly empty ones; it now offers All notebooks and the notebooks with a kept card, and shows the title plain when none does.
- **A picture call with no reported charge is priced.** A response that carried no cost (GPT Image 1 Mini in the chat) read "not priced" in AI activity. It now falls back to the model's price in OpenRouter's image directory, and older rows fill in on the next Usage open.
- **A reference popup opens in Nature Communications papers.** Clicking a superscript in a Nature Communications, Signal Transduction or Cell Death paper did nothing, because Springer Nature's reference links land on a band as wide as the page. The popup now finds the reference whose number the link names, in the right column.

## 0.179.0 (build 259) — 2026-10-29

**Highlights:**
- **A card the chat saves is checked on the chat's model.**
- **A delisted free model no longer strands a task.**

- **A card the chat saves is checked on the chat's model.** A chat on a paid model could not save a card when the Card Wording Check was set to a free model that OpenRouter had stopped serving. Saving or editing a card from the in-app chat now runs the wording check on the model the chat is using, since you asked for it there; assistants outside the app keep the Card Wording Check setting.
- **A free model that OpenRouter delists no longer strands a task.** A task whose own model was a free one that disappeared (Card Wording Check, Card Drafting) kept sending to it and failing. ForeverLM now notices, moves the task to another free model with a banner, and a free model that starts charging lets the task's backups answer instead of stopping.

## 0.178.0 (build 258) — 2026-10-29

**Highlights:**
- **A paper's figure legends sit beside its pages.**
- **A meeting's transcript can sit beside its recording.**
- **A notebook's menu opens a searchable picker.**

- **A paper's figure legends sit beside its pages.** A legend printed a few pages from its figure meant scrolling away and back. The reader's **⋯** menu has **Figure Legends**: a column beside the PDF with every figure's legend, following the page you are on, so the legend of the figure on screen is already beside it. Click a figure to go to its page. The web library's Reader has the same menu item; it lists the legends and opens the PDF at a figure, but cannot follow the page.
- **A meeting's transcript can sit beside its recording.** The meeting reader only stacked the recording above the transcript. A button above the transcript now moves it to the recording's side, with a divider to drag (double-click returns it to automatic), and it stacks again when the pane is narrow. It is off until you turn it on, so a meeting opens as before. The choice and the recording's width sync between your Macs and are settable over MCP (`reader.meeting_transcript_beside_video`, `reader.meeting_video_pane_width_fraction`).
- **A notebook's menu opens a searchable picker.** Add a Notebook to Context and the merge sheet's Into now open a picker with a search field and arrow keys, instead of a menu listing every notebook; Move to Notebook, the library's Add to Notebook and the notebook pickers in the task and goal editors use the same picker. The notebook menu no longer repeats Share with Team and Close Notebook, which live in the Share popover and the File menu.
- **A chat can point at Figure 1 of a paper that has no figure index yet.** `focus_source_anchor` refused "Figure 1" as not found when a paper's figure index had never been built; it now reads the paper's captions on the spot (free, no model) and reports an indexing failure as that.
- **`inspect_paper_figure` stops waiting on a slow figure reading.** The model call that explains a figure had no deadline, so a busy free route left the tool running until you pressed Stop. It now gives up after 45 seconds and shows the figure and its caption without the explanation.
- **A card's model chip keeps the model you picked.** The chip under a card's answer box dropped a paid pick and fell back to the Background model on the next read; it now stores the pick as Card Answer Check's own model, the same one Settings > Background > Tasks shows.
- **The Reader's tab says Video while it holds a video.** A YouTube video, a video source, an explainer or a meeting with a recording is something you watch, so its tab and icon now say Video.
- **A narrow Library column stays inside its column.** Beside the Reader at about 220 pt, the Library's list drew over Home's sidebar and cut the Meetings rows on the left; the content now anchors to the column's leading edge, and the Meetings tab's Add Meeting Folder and Add Recording buttons stack when they do not fit side by side.
- **A meeting row swaps its title instead of fading one over the other.** When a new meeting landed above a row in the Meetings list, the row below drew its old and new titles on top of each other while the list shifted.

## 0.177.0 (build 257) — 2026-10-26

**Highlights:**
- **A card's answer box has a mic and a model chip.**
- **A figure still shows when its explanation fails.**

- **`inspect_paper_figure` still shows the figure when its explanation cannot be made.** If the model call that explains a figure failed, the tool failed whole and an assistant got neither the picture nor the caption. It now returns the caption and the cropped picture and says the explanation is missing.
- **A card's answer box has the chat's mic and model chip.** The answer field on a card took only macOS dictation, with no mic button and no way to see which model checks the answer. It now looks like the chat's field, with the model chip under it and a mic whose recording meter takes the row while it is open; Stop puts the words in the field and checks them, and the x leaves them there. It is the same box in the card review, in To Check and in the knowledge map's review.

## 0.176.0 (build 256) — 2026-10-26

**Highlights:**
- **A figure's crop keeps its panel letters.**
- **Pictures can be added to a card in To Check.**

- **A figure's crop no longer starts partway down it.** On a Nature page whose figure opens with rows of panel letters and titles just under the journal's head ("Brief Communication", "Article"), the head was read as taking in those rows, and the picture began under them: Figure 1 of a Nature Biotechnology paper lost its panel letters and the titles of a, b and c. The head is now its own line only; this changes the head on 65 of the library's 2,979 figure pages, each a figure's rows or body text that had been taken in.
- **An assistant can put a picture on a card that is still in To Check.** `update_card` with `front_images` or `back_images` used to work only while that card was on screen in Memory; otherwise it answered that the card was not one of your kept cards and saved nothing. The pictures are now saved with the card whether or not Memory is open, Keep carries them and Skip drops them.

## 0.175.0 (build 255) — 2026-10-26

**Highlights:**
- **The iPhone starts on Home, with the library first.**
- **A paper opens from the Library again on the iPhone.**
- **A team's files reach its space.**

- **The iPhone starts on Home, with the library first.** Library, the Space and Memory are the first rows on Home, above your notebooks, and Home's search looks through the whole library before the notebooks. The phone no longer opens in the notebook you last worked in.
- **A paper opens from the Library again on the iPhone.** Tapping a paper, a video or any source in a Library list slid it in and then showed the list again, with the source underneath. It now opens on top. A paper with no PDF is read as its text, and Share sends the text when there is no PDF.
- **A team's files reach its space.** A team made into a space carried its sources into the space but not their text, PDFs and other files, so the iPhone and any other device found them missing. The Mac now sends each team's missing files into its space, once, and a team space made again does the same.

## 0.174.0 (build 254) — 2026-10-25

**Highlights:**
- **Share a source to ChatGPT from the iPhone.**
- **Talk is gone from the iPhone.**
- **A team's papers reach the iPhone again.**
- **Full screen: the top-left controls stand clear.**

- **Share a source to ChatGPT from the iPhone.** **Share** sits in the Reader's bottom bar where Talk was, and **Share…** is in every source's menu and swipe. A paper goes as its PDF, any other source as its text in a Markdown file; pick ChatGPT in the share sheet and it opens there as an attachment.
- **Talk is gone from the iPhone.** The Reader, a notebook's Chat tab, a notebook's menu and swipe, Home, a walkthrough's last card, a source row and the Studio's **Review me** no longer start a spoken conversation, and a notebook's guide has no **Quiz me on it** on the phone. CarPlay and **Review by Voice** in the card review stay.
- **A team's papers reach the iPhone again.** A team space made before the library moved to its new iCloud container was marked deleted and never sent anything, so a team's sources, notebooks and Pages stayed on the Mac. The Mac now makes the space again and uploads what it holds.
- **Full screen: the top-left controls stand clear.** In full screen, ‹ › and the sidebar toggle now stand just inside the pane, not across the icon strip's edge and the pane's rounded corner, and the first tab of the leftmost pane (or of a notebook's document beside its chat) starts after them instead of under them.

## 0.173.0 (build 253) — 2026-10-24

**Highlights:**
- **Pane tabs sit under the top bar.**
- **New chat is a button in a notebook chat's header.**
- **Dragging a source by its title works.**

- **Pane tabs sit under the top bar.** The tabs of a pane, and the tabs of a notebook's document beside its chat, now sit along the top edge of the pane, below the window's top bar. Dragging a tab to the side moves the tab and never the window.
- **New chat is a button in a notebook chat's header.** The chat's header has a New chat button beside the ⋯, so a second chat in a notebook is one click.
- **Dragging a source by its title works.** Pressing on the title of a notebook source row drags the row toward the chat instead of selecting the words.

## 0.172.0 (build 252) — 2026-10-24

**Highlights:**
- **A list of figures is not figures.**
- **A figure's outline sits on the figure.**

- **A list of figures is not figures.** A thesis's List of Figures (or a paper's list of supplementary figures) no longer shows up as figures, each with a box over its contents page; the figure is found where its legend is printed. A paper is read again the next time you use it, and its old rows go. Measured over 6,891 figure labels in the library, nine change, in three files: each moves from its contents page to its real page or, for one supplementary list entry with no figure of its own, goes.

- **A figure's outline sits on the figure.** The box a chat draws around a figure in the Reader, the picture it shows, and the one the phone shows now come from the page itself, not from a rectangle an AI model guessed by eye; that guess had put a box over a whole column of text on some papers. A page's first lines of text are no longer mistaken for its running head, and a rule down the margin no longer stretches a crop out to the page's edge. Measured over 3,282 figures in the library: 10 in 100 crops move (the one crop that goes away was a strip 4% of the page tall, and four figures that had none now have one); of the 270 that move and could be checked against a second figure detector (Docling), 126 land closer to it, 40 farther (29 of those only drop the margin rule) and 104 about the same, and the median agreement rises from 0.85 to 0.92.

## 0.171.0 (build 251) — 2026-10-24

**Highlights:**
- **Tabs inside a notebook.**

- **Tabs inside a notebook.** The document beside a notebook's chat now holds tabs like the rest of the app: open a Doc while the Reader is there and both stay open, with a tab strip to switch between them and a × on each. A tab closes to its neighbour; the strip's × closes them all.

## 0.170.0 (build 250) — 2026-10-24

**Highlights:**
- **Dragging a tab to the side works.**
- **See what a running step is working on.**

- **Dragging a tab to the side works.** A tab at the top of a pane, or a source-type tab in the sidebar, no longer moves the whole window when you drag it; drag a tab to the side of the window to view it beside the rest.
- **See what a running step is working on.** In AI Usage, a running step such as Source Content Cleanup has a **Show Sources** link that lists its sources by title; click one to open it in the Reader.

## 0.169.0 (build 249) — 2026-10-23

**Highlights:**
- **See whether OpenRouter used your own key.**
- **A reply's Web sources start folded.**

- **See whether OpenRouter used your own key.** In AI Usage › Activity, a row's model line now carries a **BYOK** capsule when OpenRouter billed those calls to your own provider key, and an **OpenRouter credits** capsule when Anthropic calls were billed to OpenRouter's credits instead (a partly covered row reads **BYOK 3 of 5**).
- **A reply's Web sources start folded.** The list of pages a web-searched reply read is one quiet line with a count (**Web sources 5 ›**) until you open it, so it no longer takes the room of five rows under every answer.

## 0.168.0 (build 248) — 2026-10-23

**Highlights:**
- **Choosing models no longer crashes.**
- **Disconnect a plugin from its row.**

- **Choosing models no longer crashes.** Scrolling and picking models in Settings › Chat could close the app; the model table is steady now.
- **Clicking an open source in a chat keeps it.** A click on a source's chip in the chat's tray no longer removes it from the chat; only its × does.
- **Ask about the latest Slack message.** A question about the newest message in a channel now reads that channel.
- **The Library head is quieter.** The No Cards pill is gone from it.
- **Model names read alike.** In the model directory, Anthropic's models drop the leading "Claude ", so Opus 5.5 and Opus 5.5 (batch) match.
- **Disconnect a plugin from its row.** In Plugins, the ⋯ and right-click menu on a connected plugin now has **Disconnect…** (**Turn Off…** for Calendar), so you no longer have to open the plugin's page first. A plugin with several accounts or workspaces lists each one, and every disconnect asks first. What was already imported stays.

## 0.167.0 (build 247) — 2026-10-22

**Highlights:**
- **Dragging a pane tab to the side works.**
- **Clicking on a Page puts the caret where you clicked.**

- **Dragging a pane tab to the side works.** A tab in the strip at the top of a pane no longer moves the whole window when you drag it; drag it to the side of the window to view it beside the rest.
- **Clicking on a Page puts the caret where you clicked.** Right after you type, a click no longer jumps the caret back to where you typed when the page saves, and a click in the margin beside the text goes to that line: its start on the left, its end on the right. Drag down the margin to select line by line.

## 0.166.0 (build 246) — 2026-10-22

**Highlights:**
- **Selecting text on a Page highlights what you meant.**

- **Selecting text on a Page highlights what you meant.** A drag that ends in the space under a line selects up to that line's end instead of jumping to the start of the next one, and the highlight no longer flicks back and forth as you drag down past each line. A drag that starts just under the end of a line starts there.

## 0.165.0 (build 245) — 2026-10-22

**Highlights:**
- **Click at the end of a line on a Page and the caret goes there.**
- **Updates get through networks that block the update address.**

- **A click just under the end of a line on a Page puts the caret at its end.** A click in the gap between two lines goes to the nearer one, where you clicked, instead of the start of the line below; a click just above an empty line lands on it.
- **No Unlinked References in a Page's foot.** A page titled with a common word no longer fills its foot with other Pages' prose; the foot shows the day's activity, Linked References and a daily note's earlier days.
- **Updates get through a network that blocks the update address.** When the feed cannot be read, the app checks foreverlm.com/releases instead, so Check for Updates offers the newest build with no error.

## 0.164.0 (build 244) — 2026-10-19

**Highlights:**
- **Panes hold tabs: drag a tab to the side to view it beside the rest.**
- **Show Answer flips a card to grade yourself.**
- **More flashcards carry a picture, on the iPhone too.**

- **Panes hold tabs; pins are gone.** What a pane stops showing stays one of its tabs, so opening something never covers another surface for good. A pane with two tabs or more shows them in a strip at its top, each with a ×; middle click or Close Tab closes one too. A sidebar click brings a tab already open forward, and opens anything else as a new tab in the pane you last clicked in. Drag a tab to the side of the window to view it beside the rest; drop it on another pane's strip to move it there. A third pane appears only when you drag one there.
- **Show Answer flips a card.** In a card review you can turn a card over without typing or speaking, and grade yourself Forgot or Remembered, beside the typed answer.
- **More flashcards carry a picture.** A walkthrough or course-quiz question you miss keeps the picture it was asked with, and a lecture video's slides are pictures a drafted card may show. On the iPhone every card picture now shows: this Mac renders slides, video frames, article images and drawings and hangs them on the card.
- **A book's cover reaches your other Mac.**
- **A source you save is searchable within seconds**, not only after the next launch.
- **Articles render as written.** Two dollar amounts in one sentence no longer turn into italic math.
- **A notebook window has one sidebar toggle at the top left**, and Studio's own toggle sits at the right, where the panel is.
- **A paper's cleanup no longer fails on a long chunk**, and a cleanup still queued is no longer reported as a stalled ingestion.

## 0.163.0 (build 243) — 2026-10-17

**Highlights:**
- **A figure in the chat opens beside the chat.**
- **An open animation reloads when it is saved again.**
- **A retired image or video model is replaced and you are told.**

- **A figure in the chat can open beside the chat.** Hover it for **Open beside**: the picture takes the notebook's document slot, big, with the question still on the left.
- **Dragging a picture out of the chat no longer lights "Drop into this chat".**
- **An open animation reloads when it is saved again.** A chat, Claude or Codex that saves an animation or a site while you have it open now replaces the page you see; before, it stayed as it was loaded until you chose Reload. The animation list's way in is a compose button beside its search, and it opens the animation chat; the lone link glyph on the pane's top line is gone.
- **A retired image or video model is replaced, and you are told.** When OpenRouter stops serving the model you chose for pictures or videos, the default (or the first suggested model it serves) takes its place, a toast names both, and Settings shows the same.
- **The picture sheet has a head.** Copy Image is the one primary action, a ⋯ holds Show in Finder and Move to Trash, and the prompt carries its own copy glyph.
- **Running work links to its model.** A running step in the activity list shows Change Model… and opens the setting for that task.

## 0.162.0 (build 242) — 2026-10-17

**Highlights:**
- **A Board in the Space** with a Today view for planning the day.
- **Video overview films a video**, Mnemonic Reading is made per source, and the Feynman Technique is a chip in the notebook's chat.
- **Folded Sources and Studio columns leave the notebook window.**
- **ForeverLM is free; MCP is the paid part.**

- **Video overview makes the video.** The notebook's Studio tile used to open a file panel ("Select video overviews to add to …"); it now films one, as NotebookLM does (product owner, 2026-10-17: "it should GENERATE video"). It reads the ticked papers and articles, asks the price, films in the background, and files the finished video among the notebook's sources, listed as its Video overview. A notebook with no paper or article ticked says so instead of filming from its title. Bringing in a file you already have moved to **Make ▸ Add Video File…**. Mac only; the film lives in the Mac's library folder.
- **Mnemonic reading is made from one source.** The notebook's Studio tile and the Make menu's **Mnemonic Reading…** are gone: they wrote one reading across every ticked source (170 questions over nine sources, in one sheet). Open a source and use the Reader's **⋯ ▸ Make Mnemonic Reading…** instead, for that source, or for a book's chapter or whole book. Readings you already made are unchanged.
- **Feynman Technique moves to the notebook.** It was a Studio tile that asked you to pick one paper. It is now a chip beside **Quiz me on it** in the notebook's chat: it asks what you know about the notebook, from memory, and when you have tried it fills in the gaps, naming the source each came from. Say "I want to do the Feynman Technique" in a notebook's chat and it opens too. Its answers are pictures from your sources and one short question, never a wall of text.
- **ForeverLM is free; MCP is the paid part.** The Mac app, the iPhone and iPad apps and the web library, with sync, in-app Chat, reviews and every AI feature, never lock. AI still runs on your own OpenRouter key, billed by OpenRouter at its cost with nothing added by ForeverLM, and free models cost $0. Connecting an outside assistant (Claude, ChatGPT, Grok, Gemini, Claude Code or any MCP client) is free for 7 days from your first sign-in, with no card and nothing to click, then $19 once, the Early user deal, with no subscription, in Settings › Billing on the Mac. When the free days end and nothing is paid, only MCP locks: the connection stops and an assistant's tool calls are refused, while the app keeps working and nothing is deleted. Paying brings the connection back by itself. The in-app Chat is not MCP and is never locked. Settings › Billing now reads "MCP: 7 days free, then $19 once. No subscription.", the account menu counts "MCP free: 6 days left", and Setup's welcome line says "The app is free. MCP: 7 days free, then $19 once. No subscription." The iPhone shows no price and no way to buy, since it has no MCP connection. `get_billing_settings` now describes MCP's plan, and `own_key_allowed` is gone from `get_billing_settings` and `get_own_router_key`.
- **A Board in the Space.** The Space has a Trello-style **Board**: columns of cards you drag between, and a **Today** view for planning the day. A card is a task of a notebook kept for the board; the drop line clears itself after a drop.
- **Folded columns leave the notebook window.** Fold a notebook's Sources or Studio column and it goes, with no second icon strip left behind; both toggles sit top left in the window's sidebar controls. Dragging the Sources edge no longer re-typesets the chat on every move.
- **Notebooks from chats, and a rename tool.** Turning a chat into a notebook brings its Pages and takes every source the chat linked or read, and the notebook chat can rename its notebook with `update_notebook`. Notebooks keep their emoji by default; a cover you ask for is drawn as an emoji.
- **The notebook column names the notebook.** The name leaves the crowded titlebar and heads the column.
- **Free requests used up, said plainly.** Settings says when the day's OpenRouter free-model requests are used up, and AI Usage now says API keys and opens on today's total spend. Activity's "Turn off…" opens the exact setting, scrolled to and highlighted.
- **Menus show their icons again on macOS 27**, and the toast banner centres its text with Undo and icons on one line.
- **Library and sources.** The Hidden footer of a sources list expands in place and lists every hidden book; papers with different DOIs never merge on an identical title; podcast episodes with no cover get Apple's cover, and unhiding fetches it; Reader sign-ins survive a quit.
- **To Check and cards.** A card on several sources lists them in a popover with larger pictures and a detail line each; "more sources to come" is recounted rather than a day-old snapshot.

## 0.161.0 (build 241) — 2026-10-16

**Highlights:**
- **Back in To Check** undoes the last Keep, Skip or Remove Source.
- **A chat sees every window:** the Reader and the card open in another window go with each message.

- **To Check has a Back.** Clicked the wrong thing? Back, beside the count, undoes the last decision: after I Don't Know or Check it returns to the question with what you typed still there; after Skip, Keep, Edit, Keep All or Skip All it deals that card again, unanswered, and each press steps one further back; after Remove Source it puts the source back with its cards while the removal's Undo is still open. Back also shows under "All checked". Decisions are saved once you pause for 30 seconds, close the pane or leave the app.
- **Ask in Chat from the card you are checking.** A quiet **Ask in Chat** under a card in To Check opens a new chat beside it that already sees the card, so "why is this wrong?" needs no pasting.
- **A chat sees what every window shows.** Each message now carries the sources open in a Reader and the card open in To Check in any ForeverLM window, the chat's own window first, and the chips above the composer list them all. A video playing in another window pauses when you start typing.
- **An assistant asked to open a source that is already open comes to it.** `open_in_app` brings forward the window whose Reader already shows that source instead of opening it a second time, and says so in its answer.
- **A source id a model prints becomes a citation.** Some models print a library id in their answer instead of citing; it now draws as a numbered citation with the source's card, in new replies, replies still streaming and chats saved before.
- **Quieter account menu and To Check.** The account menu no longer has the "Your own key" or "Usage is paid for" row (the OpenRouter mark already says who pays), and the hint line under To Check's buttons is gone.

## 0.160.0 (build 240) — 2026-10-16

**Highlights:**
- **One list of sources, in the Library:** card counts on every row, a **No Cards** pill, and Make Cards or Not Worth Keeping under the pointer. Memory's Sources section is gone.

- **The sources and their cards are one list, the Library's.** Memory's Sources section is gone; the Library's rows now say how many cards each source has ("3 cards", quietly at the row's end), a **No Cards** pill beside the search lists the sources in the tab that have none, with their count, and under the pointer each row offers **Make Cards** (**Make More Cards** once it has some) and **Not Worth Keeping**, which removes the source with Undo; both are on the row's right-click menu too. With **No Cards** on, **Make Cards for 10** sits at the head. The corner card's **Choose Sources** opens the Library with the pill on.
## 0.159.0 (build 239) — 2026-10-16

**Highlights:**
- **To Check grades your answer:** Right, Partly or Not quite, with one line, from the same check Review runs.
- **Remove Source** under a card you are checking drops the source with Undo and skips its other cards.

- **To Check grades your answer.** Answer a card you are checking and the same check Review runs says Right, Partly or Not quite with one line, under the fold above the answer. Keep and Skip stay yours.
- **Remove Source while checking a card.** A quiet Remove Source under the card (and in its menu) drops the source from the library as Remove does, with Undo, and skips every card of its that waits in To Check.
## 0.158.0 (build 238) — 2026-10-16

**Highlights:**
- **Memory's Sources section:** every source in your library with how many cards it has; Make Cards or Not Worth Keeping on each row, and Make Cards for 10.
- **The corner card counts sources without cards**, with Choose Sources.
- **Home** lists every chat, first in the icon strip.

- **The Library no longer has a Not in any notebook button.** The toggle beside the search, and the filter it switched on, are gone.
- **A card for the sources that have no cards.** The "Cards to check" card in the corner also counts the sources in your library that no card covers, read or not: "5 sources have no cards yet", with **Choose Sources**, which opens Memory's new Sources section. With nothing to check, the card is titled "Sources without cards". It follows the same switch, Say when drafted cards wait.
- **Memory has a Sources section, for a verdict on every source.** It lists every source in your library with how many cards it has: **No Cards** is what still waits, **All** is everything. Under the pointer each row offers **Make Cards** (**Make More Cards** once it has some) and **Not Worth Keeping**, which removes the source as Remove does, with Undo; **Make Cards for 10** makes cards for the first ten waiting together so they can link their ideas. Assistants list the same sources with the new `list_source_card_coverage` tool and decide with `save_card_drafts` or `remove_source`.
- **Home lists every chat.** The icon strip's first icon is Home, every chat you have, with search and the notebook filter; the Space no longer has a Chats row. Home opens beside, in another window, and can be hidden from Show in Sidebar.
- **Plan today on my clock.** /plan, the Today menu, the Now chip and the first-run guide send one line to the chat; the day-planning rules ride along as a built-in skill the model reads, so the long prompt is gone from the chat.
- **Several accounts per plugin.** The Linear, Notion, YouTube and X pages list every connected account or workspace as its own card, with Disconnect and Add Another; the plugins list says "N connected". Linear and Notion read tools take an optional `workspace`.
- **Google Drive, one card per account.** Each connected Google account is its own card with its folders under it and its own Add Folder; Add Another Account is one quiet action below.

## 0.157.0 (build 237) — 2026-10-15

**Highlights:**
- **Panes:** each pane's top-right corner swaps what it shows, and dropping a place onto a pane replaces it.
- **Cards:** a card can play a saved animation, reads math, and the chat adds a picture to the previous card at once.
- **Copy Conversation** works on every chat.

- **A card can show an animation.** A card's question or answer can carry one of your saved animations, which plays inline under the card's pictures, with its own controls, on the Mac and the iPhone, in Review, To Check and the Knowledge Map's review; an answer's animation stays hidden until the answer shows. It runs sandboxed, with scripts and no network. Assistants put it on a card with `update_card`, `triage_cards` or `save_card_drafts`, by passing the animation's `foreverlm-site://<animation_id>/` address in `front_images` or `back_images` (one per face).
- **Cards can carry math.** A formula or symbol written in LaTeX (`\(…\)` or `$$…$$`) on a card's question, answer or why now reads as math on the Mac and the iPhone (`k_{-1}` as k₋₁, `\frac{a}{b}` as a/b) instead of showing backslashes and braces, and the card writers use it when a card needs a formula.
- **A pane's corner changes what it shows.** Hover a pane and the icons at its top right (Chat, Library, Memory, Browser, Pages) swap what the pane shows; a narrow pane folds them into one menu, and each icon can be dragged to another pane.
- **Drop a place onto a pane to replace it.** Drag a sidebar row, a Space place or New chat onto the middle of a pane and that pane shows it; the edges still open it beside.
- **Add it to the card, even after you moved on.** Ask the chat to put a figure on the previous card and it does, whether you kept that card or it is still waiting in To Check, without asking again.
- **Cards read math.** Formulas on a card read as math, not as raw LaTeX.
- **Copy Conversation everywhere.** Copy Conversation is in the menu bar, the command menu, with ⇧⌘C, and on every chat's sidebar row.
- **Chat points at passages in notes and transcripts.** The chat can open a meeting's notes or a podcast's transcript at the passage it cites.
- **【Title】 citations are links.** A bracketed title in a reply becomes the source's link.
- **Shorter card answers.** Card writers ask what an idea means and answer in one short sentence, and never ask what a source does not claim.
- **Settings General is one column.** One row per setting, labels on the left and the controls in a single column on the right.
- **OpenRouter logo on your own key.** The account menu's own-key row shows the OpenRouter logo.

## 0.156.0 (build 236) — 2026-10-15

**Highlights:**
- **Make me plan:** an option that opens the planning chat by itself each morning and keeps the card until the day is planned.
- **Cards:** a picture can be added to the card you are checking, no more easy/medium/hard label, and the Why reads as part of the answer.
- **To Check:** the iPhone asks before it shows the answer.
- **Show Passage** opens a recording at the words; **AI Usage** sits under the OpenRouter button.

- **Add a picture to the card you are checking.** Ask the chat beside To Check to add a figure it showed ("can you add it to the card?") and the picture goes on the card in front of you. It waits with the card: Keep carries it, Skip drops it. Assistants do it with `update_card` and `back_images` (or `front_images`) on a card still to check.
- **Cards no longer say easy, medium or hard.** A model used to guess a difficulty when it drafted a card and the card wore it, a small MEDIUM over the question, in To Check, in the review and in the deck a chat shows. That guess said nothing about how you find the card, so it is gone, on the Mac and the iPhone, and nothing asks for it any more (`save_card_drafts` and `save_mnemonic_reading` no longer take a `difficulty`). How hard a card is for you is something your answers will show over time.
- **Why the answer holds reads as part of the answer.** On the back of a card it is now one plain sentence under the answer, without the small WHY label, on the Mac's review, To Check and All Cards, on the iPhone, and in Edit Card. Drafted cards are asked to give the cause or the evidence that makes the answer true, not the answer again or what the author did.
- **Make me plan.** Settings → General → Day has a new switch. On a morning when your calendar holds nothing you planned, the planning chat opens by itself the first time you are at your Mac, and the "Plan your day" card cannot be closed or hidden until the calendar holds a plan of yours. Off by default; assistants read and set it as `force_planning_the_day`.

- **AI Usage is under the OpenRouter button.** The sidebar's OpenRouter button opens AI Usage beside what is running now.
- **Show Passage opens at the words.** From a video, podcast or meeting, Show Passage opens the recording at the passage, not at its start.
- **To Check asks before it answers, on the iPhone too.** The iPhone's To Check shows the question and waits for your answer before the back; on the Mac the answer field keeps the keys until the back shows.
- **The morning banner suggests cards for what you added.** It also offers cards for what you added to the library that day.
- **Chat sources are links.** The chat cites a source only as a link, never as a bracketed number with an id; and a bare "this" or "that" beside a card is answered from the previous reply and the card together.
- **Better card openers.** The walk and quiz writers stop opening cards with "In this paper", "In this lecture" or "In this course".

## 0.155.0 (build 235) — 2026-10-15

**Highlights:**
- **Cards on every source that prints them:** one card stands on both sources, and its question has one answer.
- **Edit Card, Copy Card ID, Draw Picture:** the editor is the card itself; a figureless card gets a diagram.
- **Plan my day:** a chat that proposes the day at once and revises as you answer.
- **No unattended AI:** the evening day close and every pass that ran on its own are gone.

- **Draw Picture on a card to check**: a card from a podcast or article, which has no figure to show, can be given a diagram of its answer from the ••• over the card. It is drawn only when you choose it, and kept if you keep the card.
- **The evening day close is gone,** with its "Close the day at" setting and the `close_day` tool. ForeverLM no longer runs AI in the background at the end of the day: no folding chats into understanding documents, no idea extraction, no background card drafting or rewording, no notes written from your day, and no re-checking of kept cards. Cards still draft as you finish a source when that switch is on, and the notes you add yourself stay.

## 0.154.0 (build 234) — 2026-10-14

**Highlights:**
- **Lay Out the Talk:** a video's slides on a canvas as a storyboard, with the papers each slide cites hung under it.
- **Cited on this slide:** a slide's inspector places or adds the papers read off it.
- **Canvas fixes:** notes land where you typed them, Undo stays yours, and assistants no longer move what you placed.

## 0.153.0 (build 233) — 2026-10-14

**Highlights:**
- **Speaking to a canvas uses your Dictation model,** the one chat uses, so it hears you better.
- **The bar shows each step** as the canvas carries out your request.

## 0.152.0 (build 232) — 2026-10-14

**Highlights:**
- **Keep or set aside what Ask suggests, by speaking** ("keep the first two").
- **Speaking to a canvas understands more:** words under a card, a page turned, a note told from a paper.

## 0.151.0 (build 231) — 2026-10-14

**Highlights:**
- **Speaking to a canvas is steadier:** it waits for your library at launch, retries a failed request at once, and its bar says what it did.
- **Tidy Up makes room** without piling cards onto others.

## 0.150.0 (build 230) — 2026-10-14

**Highlights:**
- **Speaking to a canvas puts things where you say** ("below the Mitophagy region", "between the two regions") and keeps the canvas tidy.
- **Tidy Up makes room** instead of covering cards.

## 0.149.0 (build 229) — 2026-10-14

**Highlights:**
- **Speak to a canvas (beta):** hold S, say what to change, and it changes about a second after you let go.
- **A paper reads the moment it is added**, its cleanup running in the background.

## 0.148.0 (build 228) — 2026-10-13

**Highlights:**
- **ForeverLM works like Codex where the two share a surface.** Pages, the chat, the Space, Plugins and the keyboard now follow Codex first, with ForeverLM's own features on top.
- **Pages:** Codex's slash menu and selection bar, Copy link on a block, the page's headings at its edge, comments on the words in threads, page activity beside the page, and Ask for change written into the page with Accept and Undo.
- **Chat:** `@` finds sources, Pages, chats and notebooks; Try Again, Edit, Find in chat, a queue you can manage, drafts kept across a quit, and Codex's thread commands.
- **A command menu (⌘K or ⇧⌘P)** and Codex's keyboard shortcuts, listed with ⌘/.
- **The Space:** choose several things at once, search inside pages, sort by last activity, and spaces go to Trash.
- **Plugins** reads as Codex's, with your skills in a Skills tab beside it.

## 0.147.0 (build 227) — 2026-10-13

**Highlights:**
- **The chat shows what is open beside it**, and a × leaves a source out.
- **A + on the icon strip starts a new chat**, and any Space place can be dragged onto the strip to stay there.
- **A book reads the moment you add it.** A PDF or EPUB book opens whole at once; its details and chapters are found in the background, and what you mark and where you read to meanwhile move to its chapter.
- **An ebook PDF is never treated as a scan**, so a picture cover no longer sends pages to OCR proofreading.
- **A text file or dropped text is in your library at once**, under its own name; its title follows.
- **A Reader window shows a web page while it is fetched**, as the Reader beside the library does, instead of a spinner.
- **A podcast transcript reads the moment it is fetched**, laid out in paragraphs; speaker names and formatting follow in the background, two episodes at a time, and survive a quit.

## 0.146.1 (build 226) — 2026-10-13

**Highlights:**
- **Typing straight after Return in a list keeps every letter**, where the first ones were scrambled.
- **Empty lines are stored as blank lines**, not `<br />`.

## 0.146.0 (build 225) — 2026-10-13

**Highlights:**
- **Writing in a Page is smoother**: the Mac's own caret, nothing typed is ever taken back, ⌘Z stays in the page, and the caret stays put when a teammate's edit or a picture arrives.
- **Edit with AI shows its proposal as the page will**, with the changes marked and a passage's sources kept out of sight.
- **Pasting behaves**: pictures are kept, a PDF quotation becomes paragraphs, an article's citation numbers become footnotes.

## 0.145.0 (build 224) — 2026-10-12

**Highlights:**
- **A book is one file**: a PDF or an EPUB is kept as itself, and books split by earlier builds are put back together on the first launch.
- **Every paid background step has a Stop**, and a stop lasts until Resume.
- **Add Book reads scanned PDFs** and takes several books at once.

## 0.144.0 (build 223) — 2026-10-12

**Highlights:**
- **To Check deals a card at a time**, with Skip, Edit and Keep under it.
- **Chat answers much sooner**: a request carries the everyday tools and loads the rest when it needs them.
- **Explainer and Feynman Technique take podcast episodes**, not only papers.

## 0.143.4 (build 222) — 2026-10-12

**Highlights:**
- **A notebook's Sources column reads like NotebookLM's**: one line a source, the kinds as words.
- **An empty notebook's column says what to do** in Library, Web and PubMed.

## 0.143.3 (build 221) — 2026-10-12

**Highlights:**
- **A hover is a lighter grey than a selection.**
- **A notebook's Sources column shows the Library itself**, to drag from or search.
- **Studio's tiles put the word beside the icon.**

## 0.143.2 (build 220) — 2026-10-12

**Highlights:**
- **Every list in the Space is laid out the same way**: its name, the search, one pill named for what it holds, and the same row of filters.
- **Start Pomodoro Timer… asks what the session is for**, and names the session after it.

## 0.143.1 (build 219) — 2026-10-12

**Highlights:**
- **New menus are a card with a glyph on every row**, grouped and spaced like Codex's.

## 0.143.0 (build 218) — 2026-10-12

**Highlights:**
- **The top left is the traffic lights, ‹ › and the sidebar toggle.** ‹ › go back and forward through the places a window showed.
- **The icon strip keeps shortcuts.** Its ⋯ opens any place and keeps the ones you use on the strip; the strip itself never folds.
- **An empty canvas is somewhere to drop things**, with the Library beside it.
- **The Reader's ‹ goes back to the Library or Space it covered.**
- **Podcasts played in Apple Podcasts count as listening** on the day they were played.

## 0.142.1 (build 217) — 2026-10-12

**Highlights:**
- **Screen record mode keeps the model chip.** The mode chooses what a recording shows and hides your name (a stand-in, Richard, takes its place); what the app can do stays the same.
- **Fetching many transcripts at once no longer crashes ForeverLM.**
- **Podcasts with a transcript are no longer listed as having no text yet.**

## 0.142.0 (build 216) — 2026-10-11

**Highlights:**
- **Check checks your answer.** Type or say what you remember and a model judges it: right, partly or not quite, with what was missing. Its verdict is the grade you confirm with one key, or overrule.
- **A card never asks about "this lecture".** Every card is checked before it is saved, and the cards you already have are rewritten once where they point at a lecture, paper or talk without naming it.
- **Feynman Technique in a notebook's Studio.** Pick a paper and explain it from memory; the chat asks, one question at a time, where your explanation has a gap.
- **Clicks feel instant.** The Library, its search and Settings no longer redo whole-library work on every click or keystroke.

## 0.141.0 (build 215) — 2026-10-11

**Highlights:**
- **The chat looks like Codex.** A solid composer card with your notebook on a tray behind it, a dark send button, your messages as a light pill with Copy, and replies in Codex's reading rhythm.
- **Cards ask for your answer.** Type or say what you remember, then Check, or press I Don't Know.
- **Setup asks one thing at a time.** Each page has one question and one button.
- **A chat can open a paper and point at what it explains**, and "open my notebook" really opens it.
- **A notebook made from a chat starts with that chat's sources**, and its suggestions follow them.
- **Free mode is gone**, and "What I'm working on" is kept in the background instead of as a page.

## 0.140.0 (build 214) — 2026-10-11

**Highlights:**
- **Memory cards look like cards.** Reviewing, the Memory pane, To Check and a chat's saved cards now show each card as an index card, with a deck that shows how many are left and a strip of how each card went.
- **Papers you marked paywalled stay marked.** Some papers marked paywalled long ago came back as "PDF needed" after the move to the new iCloud sync. A paywalled paper without its PDF now syncs as paywalled; one that already lost the mark needs Mark as Paywalled once.
- **Selected papers stay readable.** Selecting papers in the Library no longer hides their byline and "PDF needed" in the selection colour, and "PDF needed" sits at the end of the byline.

## 0.139.2 (build 213) — 2026-10-11

**Highlights:**
- **Dragging the Library to the edge of the window docks it.** With the Library filling the window, dragging its sidebar row to an edge now docks it there and Chat takes the rest of the window; dropped on the other edge, it moves across.

## 0.139.1 (build 212) — 2026-10-11

**Highlights:**
- **iCloud sync survives a move to another Apple team or container.** A Mac that kept the old container's sync state used to read an empty new container as "your data was removed from iCloud" and stop; it now starts fresh there. A real purge in the same container still waits for you.
- **"Upload my library to iCloud again" uploads everything.** It no longer treats a library as already seeded when only the old container had been.

## 0.139.0 (build 211) — 2026-10-11

**Highlights:**
- **The library is one pane you drag in.** The Sources panel on the right edge is gone. Click **Library** in the sidebar and it fills the window, or drag the row to an edge of the window and it docks beside your chat, a Page or a canvas, with the same tabs, search and row menus. Its sources drag into a chat or onto a canvas.
- **Google Drive asks you to sign in once.** One read-only sign-in, then a folder chooser inside ForeverLM (My Drive, Shared with me, shared drives and search). A disconnected or revoked connection shows **Reconnect Google Drive** above Drive recordings and the Meetings list, and Cancel appears wherever the app waits for Google.
- **Setup's AI step is two short pages.** **Connect OpenRouter**, then **Pick your models**, one question at a time; the data-policy note and Free mode row stay in Settings › AI Usage.
- **A paper's question markers are sharp.** The ?, ✓ and ↻ markers in a PDF's margin are drawn by the Mac at full resolution at any zoom, and clicking one opens its question as before.
- **Clicking the calendar glyph no longer quits ForeverLM.** The pill that names an icon-strip button on hover is measured once, so it can no longer resize itself until macOS ends the app.
- **7 days free, then $19 once.** The paid app's free days are 7, taken from the account server, and the pay screen says "Your free days are over". The account page on foreverlm.com is **Billing** alone: its usage totals and breakdowns are gone, since what your key spends is on OpenRouter's activity page and in Settings › AI Usage.

## 0.138.1 (build 210) — 2026-10-10

**Highlights:**
- **ForeverLM is a paid app: 7 days free, then $19 once. No subscription.** Your first sign-in starts 7 free days of the whole app, with no card. After that, the Early user deal is $19, paid once, in Settings › Billing, and it covers the Mac, iPhone, iPad and web library, unlimited notebooks and sources, and Claude, ChatGPT, Grok or Gemini over MCP. AI runs on your own OpenRouter key, at OpenRouter's cost. ForeverLM adds nothing. Free mode costs $0. An unpaid account locks after its 7 free days and nothing is deleted: your library stays in your iCloud Drive (ForeverLM folder), as plain files you own, and paying restores everything. Believer, Monthly, Yearly and Lifetime are no longer sold.
- **ForeverLM is now published under its own developer account**: the app is signed by ForeverLM and your library moves to a new iCloud store. Nothing is lost: your library stays on this Mac. Once, choose Settings › iCloud › **Upload my library to iCloud again**, sign in again, allow macOS's permissions again, and enter the keys kept in your Keychain (your own OpenRouter key, Google and Zoom) once more. Narration made before the move comes with you.
- **The Space is home**: notebooks, pages, sites, lists and chats are items in one place, with your own spaces, a Chats list, and a sidebar like ChatGPT's.
- **Pages work like ChatGPT's**: type / for blocks, footnotes, and a side chat from any page.
- **A quieter window like Codex's**, with one icon rail and the calendar as a glyph above your account.
- **Reading views and cleaner Listen**: articles and papers read cleanly, and Listen cleans every text with a model first.
- **Paper metadata arrives in seconds**, and a preprint and its journal version sit side by side.
- **Change the model behind anything you are charged for**, from Settings › AI Usage › Activity.
- **Sites stay in your library**: nothing is published to the web any more.

## 0.138.0 (build 209) — 2026-10-10

**Highlights:**
- **The Canvas does what Sapience showed (beta)**: a paper shows its PDF page and turns pages in place, any card carries a note on why it is on the canvas, arrows can be For or Against and gather into a brace, mind maps draw small nodes with a colour per branch, questions carry a ? that turns into ✓, Ask makes a Mind Map or breaks a question into questions, and the chat beside a canvas shows the cards you added as chips (Add to Chat, ⌘L).
- **Sites stay in your library**: nothing is published to the web any more.
- **Selecting text no longer brings up Apple's badge and underlines.**
- **The Space has a Chats list**, and the Notebooks list a New Notebook button.
- **Change the model behind anything you are charged for**, from Settings › AI Usage › Activity.

## 0.137.0 (build 208) — 2026-10-10

**Highlights:**
- **Narration made before the move comes with you**: once your library has arrived, the narrations in ForeverLM's old iCloud Drive folder are copied to this Mac and sent to iCloud in the background.
- **Signing in clears the home's "Sign in with Apple to use ForeverLM AI." notice** as soon as the sign-in lands.
- **Notebooks are back in the Space's sidebar**, above Courses.

## 0.136.0 (build 207) — 2026-10-10

**Highlights:**
- **ForeverLM is now published under its own developer account**: the app is signed by ForeverLM and your library moves to a new iCloud store. Nothing is lost: your library stays on this Mac. Once, choose Settings › iCloud › **Upload my library to iCloud again**, sign in again, allow macOS's permissions again, and enter the keys kept in your Keychain (your own OpenRouter key, Google and Zoom) once more.

## 0.135.0 (build 206) — 2026-10-09

**Highlights:**
- **The Canvas works like Heptabase's whiteboard**: write an Idea right on its card; give cards a size, a fold and a colour; draw curved, straight or elbowed arrows with heads, dashes and colours; make a region a mind map; turn on Focus mode or the minimap; use Heptabase's keys; right-click anything for its menu; open any card beside the Canvas, or ⌘-click it into a popup.
- **Bring anything onto a canvas**: drop Finder files, pictures and links, paste, or drag a chat or an answer onto it; Add to Canvas ▸ is on every source, Page, Idea and chat, and a card says which canvases hold it.
- **Canvases export, keep versions and publish**: Export as Image, Copy as Markdown, named versions you can go back to, and Publish… as a page on the web.
- **The Home page is gone; the Space is home**: every notebook and course is in the Space's All list, archived notebooks are in Trash, and Group by Collection groups them.
- **Day is the calendar glyph above your account**: click it for today's schedule.

## 0.134.1 (build 205) — 2026-10-09

**Highlights:**
- **Beta updates reach your Mac sooner**: the update is offered the moment a build is uploaded; the smaller delta downloads are added to the feed a few minutes later.

## 0.134.0 (build 204) — 2026-10-09

**Highlights:**
- **A paper on the Canvas can show only its figures**: Lay Out ▾ on a selected paper offers Pages, Figures Only and Figures + Extended Data — one card per figure, cut from its page by the paper's printed captions and named by its label; the region's inspector switches a laid-out paper between Pages, Figures and Figures + Extended in place. Assistants get the same through build_canvas (pdf_pages show).

## 0.133.0 (build 203) — 2026-10-09

**Highlights:**
- **Regions inside regions on the Canvas**: draw a region inside another and it is inside it — moving the outer one carries everything in it, and zoomed out every region folds into a face of your own Ideas, with the regions inside it as tiles until they are too small to read. The canvas's name is followed by the path of regions you are in (Canvas › Mootha › mtDNA mutations); press a step to zoom out to it, ⌘↑ climbs out, ⌘↓ dives in.
- **A paper's pages are cards on the Canvas**: select a paper with a PDF and press Lay Out Pages for one card per page, left to right in a region named for the paper; the triangle before any region's name folds it up to its name and count.
- **Your calendar on the Day clock**: the Activity pane is now Day (a Day row in the Space sidebar), with the Mac Calendar's events as a lane beside the log on the same hours; a click opens the event in Calendar.

## 0.132.0 (build 202) — 2026-10-09

**Highlights:**
- **Smaller updates**: an update downloads only what changed since your build, and the voice-picker samples are no longer part of the app (they load the first time you tap a voice).
- **Assistants can use the Canvas tools on any Mac**: the Canvas and Atlas tools are no longer limited to beta sign-ups, so an assistant connected to ForeverLM can lay a paper out on a canvas.

## 0.131.0 (build 201) — 2026-10-09

**Highlights:**
- **Paper metadata arrives in seconds**: a paper's title, authors and venue are read from its PDF's first pages straight away instead of waiting on publisher and registry lookups.
- **A preprint and its journal version sit side by side**: adding the published paper no longer says the preprint is already in your list; the preprint stays with its notes and chats as an earlier version.

## 0.130.0 (build 200) — 2026-10-09

**Highlights:**
- **Canvases in a notebook** (beta features on): a notebook's Studio has a Canvas tile and lists its canvases, its canvas's tray opens on its sources, and a source or Doc set down in its frame joins the notebook.
- **Passages on the Canvas**: a highlight in a paper shows as its quoted words, and a double-click opens the paper at them. Drag a highlight from the Reader's notes onto a canvas, or choose Add to Canvas.
- **Assistants can lay a canvas out**: one call writes note cards and quoted passages, groups them in labelled regions and draws arrows between them.
- **Notifications center**: the × on a corner card hides it under a bell above your avatar, where each card's own × answers it.

## 0.129.0 (build 199) — 2026-10-08

**Highlights:**
- **Reading views**: in the Reader's ⋯ menu, Reading View… takes your own words, such as "remove the inline citations", and hides what a model names on the page. The article is unchanged, and Show Original brings it all back. Chats can do it too, through four new tools.
- **Listen cleans every text with a model**: citations and the reference list are left out of the narration, for papers, articles, books and courses alike.
- **Listen starts sooner and finishes more often**: audio plays as the first parts land, cloud voices make 40 parts at a time, and a stuck narration can be finished by making only the missing parts.
- **Background work has one indicator** above your avatar, with its stage, progress and Stop.

## 0.128.0 (build 198) — 2026-10-08

**Highlights:**
- **Canvases in the Space** (beta features on): make as many canvases as you like; each is listed under Canvases and in All beside your pages, opens beside the Space sidebar, and files into a space, pins and goes to Trash like a page.
- **Lists of goals and ideas**: New ▾ › Goals List or Ideas List, or the Create in Space strip, makes a list in the space you are in; open it to set goals or jot ideas straight into it.
- **The Space on the iPhone and iPad**: Home › Spaces lists your pages as the Mac does, and a page opens in the Mac's own editor to read and edit.

## 0.127.0 (build 197) — 2026-10-07

**Highlights:**
- **The window looks like Codex's**: the icon strip and the whole title bar are one light grey band, and everything else sits on one card beneath it with a single rounded corner.
- **Footnotes in Pages**: `/` Footnote or ⌥⌘F adds a numbered note at the foot of the page; rest on a number to read it, click to go there.

## 0.126.0 (build 196) — 2026-10-07

**Highlights:**
- **Pages more like ChatGPT's**: a handle beside each block to drag it or open its options, @ mentions, subpages, Pin with a Pinned section in the Space, and a tool pill at the top of an open page.
- **Chat from a page is a side chat**: a small card over the page that keeps the page and its sources in context, and × puts it away.
- **Source search no longer stalls**: the Add sources picker narrows as you type, and it never offers a hidden source.

## 0.125.0 (build 195) — 2026-10-07

**Highlights:**
- **One icon rail everywhere, with Home for your notebooks**: the narrow rail (Home, Spaces, Memory, Library, the Canvas) is the same in every window, and Home's own sidebar lists your notebooks and chats.
- **Each background task can have its own model again**: Settings › Background has Text-only, Multimodal and Tasks tabs, and a meeting that must stay off a free model now waits instead of running on a model you never chose.
- **Settings › AI Usage is quieter**: one line per row, Activity opens on Today, and an item opens its source, notebook or chat.
- **Opening a meeting recording no longer transcribes it**: Get transcript is a click, so nothing is billed by looking.

## 0.124.1 (build 194) — 2026-10-07

**Highlights:**
- **Chat fixes**: a retried reply is timed from the retry and shows only the pages it wrote, and a chat continued on the web or the iPhone no longer feeds the model the page and card lines a Mac reply stores.
- **Spaces stay in step**: a space deleted on another device leaves this Mac's sidebar at once, and a duplicated page stays in its space.
- **A stuck assistant call can be hidden**: 15 seconds after Stop, its row in the work chip shows ×.

## 0.124.0 (build 193) — 2026-10-07

**Highlights:**
- **Quieter, like ChatGPT**: the rail has no counts, Sources and the Library are grey, and notebooks, Memory, Goals, the Reader, Activity and Settings show fewer buttons and say less.
- **Chat like ChatGPT's**: a reply's thinking and tool steps fold into one "Worked for …" line with Copy, Side question and ⋯ beneath, a page it wrote is a card with Open, and the composer is one box with "+" on the left and one model chip.
- **Spaces of your own**: make spaces in the Space and file pages with Move to Space, and a page keeps its earlier versions under Version History….
- **Background work is one chip** at the bottom of the window.
- **The iPhone and iPad draw less too**: one chat composer, and Home, Sources, Studio, Memory and Settings without the extra buttons.

## 0.123.0 (build 192) — 2026-10-06

**Highlights:**
- **A beta says so**: while your Mac runs a beta, **ForeverLM → About ForeverLM** reads "Version 0.123.0 Beta (192)", and the version under Settings says Beta too. The word goes once that build becomes a regular release.

## 0.122.0 (build 191) — 2026-10-06

**Highlights:**
- **Think first**: ForeverLM can ask for your own take before it shows what it wrote, on a source's Levels, a report, Find directions and a notebook chat's questions, and keeps what you said.
- **Go deeper**: in a review chat, once a topic has come back whole, Go deeper asks a question past recall; in card review, Go Deeper (D) answers a card Remembered and asks one question past it.
- **Cards a chat makes show in the chat**: a small deck in the reply, with Check Cards and Keep All.
- **A change from another device stays**: saving an older copy of a source no longer undoes a title or an author fixed on your other Mac or iPhone.

## 0.121.0 (build 190) — 2026-10-06

**Highlights:**
- **Pages are ChatGPT's Space**: Docs are Pages now, and their tab is one sidebar for New page, All, Pages, Sites, Images, Ideas, Google Drive, Recents and Trash, beside lists you can search, sort and show as a grid.
- **Type / in a page**: write with the AI, add a page inside this one, a picture, a file, a visualization, assistant instructions or a prompt, or any basic block.
- **Quieter top bars**: a page shows its menu and Share, a paper in the Reader its title, ⋯ and ×, a chat its title, ⋯ and ×; everything else moved into the ⋯.
- **The window is an inset card**: the content sits on a slightly deeper window color with rounded corners, as in Codex.
- **To Check reads as cards**: each card to check is drawn as the card it will be, with its actions under it and Keep in a bar at the bottom.
- **Chat can open things**: ask the chat to open a notebook, a page, a source or a quiz, and it shows it in the window.
- **Changes from your other devices show at once**: a title or an author changed on your iPhone or another Mac shows on this Mac without a relaunch.
- **Cheapest models first**: All models on OpenRouter sorts every maker's models by price.

## 0.120.0 (build 189) — 2026-10-06

**Highlights:**
- **Get beta releases**: Settings › General › Updates › Get beta releases brings new builds to your Macs before everyone else, through the usual update notification. The Canvas and the Atlas are beta features now, so they show only with it on.
- **Notes as a graph**: every Doc lists its Linked and Unlinked References, `((` drops in a block reference, `[[` links pages, Ideas and dates, and Daily Notes keeps a page for each day.
- **Docs and Goals on the home**: the Artifacts tab is gone. Docs (with Sites and Ideas) and Goals have tabs of their own, and pictures, audio overviews, films, walkthroughs and narrations live in their notebook's Studio.
- **The notebook List names each notebook's sources**: the first one and "+30 more", and a click lists them all.
- **Notebook icons are the drawing alone**, bigger and with no square behind them.
- **New prices**: Monthly is $4, and early adopters can take Believer at $19 a year, a price that never goes up, starting with a free week that needs no card.
- **Whole text**: podcast transcripts and articles that older builds cut at 50,000 characters are whole again, invisible hyphens no longer split words, and archived or deleted sources no longer turn up in search.

## 0.119.0 (build 188) — 2026-10-06

**Highlights:**
- **Five new ways to make sense of a field**, built to try side by side: keep the ones that help and the next release drops the rest.
- **Ask the Canvas**: select cards or a region, and under ✦ Ask in the inspector choose Bridge, Connect or Gaps for the papers that bridge them, the arrows between them, or the questions they leave open. Keep the dotted proposals you want.
- **The Atlas**: View › Atlas (⌥⌘A) lays a topic out as concepts from your library, each readable at four depths, from a few words to step by step, with the terms a newcomer needs.
- **Memory on the Canvas**: the brain switch shows which cards and regions you are forgetting; Review Here asks their cards in place, and Make Cards drafts cards from your Ideas and arrows.
- **Levels in the Reader**: the Levels button opens a paper's gist, a line per section and per paragraph beside it, and its key terms one press from a card.
- **Canvas cards say what they are about**: a placed paper reads as a few words far out, its finding closer in, and more up close.

## 0.118.0 (build 187) — 2026-10-05

**Highlights:**
- **A smoother Canvas**: cards slide to where they go instead of jumping, a pinch zooms, ⌘Z undoes, and resting the pointer on a card shows it in full.
- **Notebooks on the Canvas**: a notebook you set down stays linked to it, takes in the sources you add later, and zoomed out reads as its takeaways.
- **Calmer clicking on the Canvas**: pressing no longer shuffles the cards, a drag across empty canvas selects, and a card lands in the slot you let it go over.
- **Docs fold like an outliner**: fold a bullet's sub-bullets or a heading's section, and a doc reopens folded as you left it.

## 0.117.1 (build 186) — 2026-10-05

**Highlights:**
- **Your library's upload to the new iCloud store resumes and finishes**: a size check stopped it at its first step on every round.

## 0.117.0 (build 185) — 2026-10-05

**Highlights:**
- **A series folds into one card on the Canvas**: a book's chapters, a show's episodes or a course's lectures become one stacked card with its cover; double-click to fan it out.
- **The Canvas shows pictures**: covers, a PDF's first page and artwork, as the Library's rows do.
- **The Canvas reads at every zoom**: a region's name and summary sit above its frame, and no card shows a title cut to three letters.

## 0.116.0 (build 184) — 2026-10-05

**Highlights:**
- **The move to the new iCloud store finishes**: a Mac that had to postpone its catch-up of the old store now runs it, then uploads your library.
- **The Map is now the Canvas**, and it holds what you think rather than every source you own.
- **The Canvas goes on across a second display** with Extend to Other Display.

## 0.115.0 (build 183) — 2026-10-05

**Highlights:**
- **Your library moves to ForeverLM's new iCloud store** on first launch: per-record sync, teams as shared spaces, and an iPhone and web that read your whole library. Settings › iCloud shows the move until it is complete.
- **The Map**: your whole library on one zoomable plane, arranged by you.
- **Notebooks**: Add to Sources files into the window's notebook, citations from outside the notebook are marked with Add to Notebook, a notebook keeps its suggested questions, and Studio lists Make Cards runs and pictures.
- **Cards on the iPhone**: To Check with Keep, Edit and Skip, and cards that agree between Mac and iPhone.
- **Courses** on the iPhone, iPad and web home, and a **Not in any notebook** filter in the Library.

## 0.114.0 (build 181) — 2026-10-05

**Highlights:**
- **A mnemonic reading is drawn on the paper's PDF**: a marker in the margin beside each passage a question tests, and a card that opens at the marker.
- **The Reader stands left of the chat** in a notebook, with the swap arrows back on the divider.
- **Every display, layout and remembered choice is settable over MCP**, so your assistant can set what you can.
- **A book counts once** in a notebook's source count, and **a long notebook title wraps** in full.
- **Fixes**: the notebook window's icon strip no longer cuts across the traffic lights, and a highlight's colour edit keeps its long note.

## 0.113.0 (build 180) — 2026-10-04

**Highlights:**
- **A notebook is a notebook everywhere**: the app, the storage and the MCP tools say notebook, and links to a notebook say notebook too.
- **Courses are their own thing**: a course belongs to no notebook, and shows as a card on the Notebooks home.
- **A banner the morning after**: finish something and the next day asks whether to make it into cards.
- **Mnemonic readings**: read a book with questions in it, on the Mac, the iPhone, the iPad and the web.
- **A shorter rail and a list view of your notebooks**, on the Mac, the iPhone and the iPad.
- **A new notebook needs no name**: the title is made once you add sources.
- **Video overviews**: a notebook holds them, and you can import one from Gemini Notebook.
- **A read-aloud model is tested before it is used.**
- **Groundwork for the next iCloud store**, built and not switched on yet.

## 0.112.0 (build 179) — 2026-10-03

**Highlights:**
- **Share a notebook in one step**: Share at a notebook's top right invites people or copies a link, and its sources go with it. The first time, ForeverLM asks you to confirm you have the rights to share them.
- **Collections**: group notebooks into collections, with a Collections tab on the Notebooks home, on the Mac, the iPhone and the web.
- **Notebooks in colour**: each notebook is a soft-coloured card with its emoji, and each Studio tile wears its own colour.
- **A notebook's chats read what you tick in**: its own ticked sources, and a linked notebook's only once you tick it; the Studio uses only the notebook's own sources.
- **All chats**: every chat in a notebook, searchable by title.
- **A quick assistant over any app**: ⌃⌥Space brings up a listening bar that hands what you say to a new chat.
- **Podcasts you confirm**: a found episode waits for your Confirm, and a confirmed one fetches its transcript under its show's name and picture.
- **Your library is copied before it updates**: a copy beside it that takes no extra disk space at first, as groundwork for ForeverLM's next iCloud store.

## 0.111.1 (build 178) — 2026-10-02

**Highlights:**
- **Apple Podcasts episodes import natively**: a pasted episode link, or one added by an assistant, goes directly to the named episode and fetches its transcript after confirmation.
- **Podcast confirmation works through assistants**: `resolve_podcast_match` now confirms the exact match offered by `find_podcast_match`, instead of losing it between calls.

## 0.111.0 (build 177) — 2026-10-02

**Highlights:**
- **A notebook in three panels**: Sources, the chat with the full Reader beside it, and Studio, as in Gemini Notebook. Studio stays on screen while you read: opening a paper folds Sources to a strip of its sources.
- **One search for your sources**: the Sources column searches the notebook and your whole library as you type, and the web or PubMed when you press Return; results arrive as a card that widens into the whole list.
- **The rail steps back in a notebook**: a narrow strip of icons, with the notebook's chats in a menu, in the chat's header and under an empty chat.
- **Studio says what it made**: "Briefing · 6 sources · 1h ago", a dot until you open it, Rename, and Prompt and Sources.
- **Notebook Settings**: a notebook's instructions, description, Goals, Tasks and Files, from its name.
- **Your cards on the iPhone**: today's cards one at a time, across every notebook or one, a notebook's Practice, and your library from a notebook's Sources.
- **The web notebook too**: the same search, settings in a dialog, the full Reader beside the chat, and tabs on a narrow page.

## 0.110.0 (build 176) — 2026-10-02

**Highlights:**
- **Notebooks at the center**: every window opens in the notebook you were working in, and the Notebooks home (⌘P) and your whole library, full window (⇧⌘L), are one click away.
- **A notebook's Studio makes things**: an audio overview, cards, a report, a course or an explainer from its ticked sources, and everything it makes stays in the notebook and opens beside the chat.
- **Reports from your sources**: a briefing, a study guide, questions for a meeting, feedback on a document, or your own, each claim citing its source.
- **The rail leads with your notebooks**: New chat, Memory, Browser and Library at the top, then your notebooks with their chats; the home's Artifacts tab shows what is not in a notebook yet, with Add to Notebook.
- **Memory is your cards**: drafted for you as you finish sources or with Make Cards, checked in To Check, reviewed one at a time and sometimes worded differently, across every notebook or one; Practice goes through one notebook's.
- **Voice on iPhone and CarPlay talks turn by turn** with your chat model; dictation writes your words after you stop.
- **The iPhone opens on your notebooks**, each with Sources, Chat and Studio.
- **On the web**: a notebook writes reports, asks your Mac for audio overviews, cards and courses, and dictates again.

## 0.109.0 (build 175) — 2026-10-01

**Highlights:**
- **A notebook fills the window**: open one and its sources sit on the left with a tick for what its chats read, the chat and what you are reading in the middle, and your library on the right to add from in one click. Each window keeps its own notebook.
- **Add sources from anywhere**: search your whole library, paste a link, drop a PDF, or let Discover find what the notebook is missing on the web.
- **Audio overviews**: a notebook makes a spoken overview of its sources, priced before it starts, that plays on your Mac, iPhone and CarPlay.
- **Chat answers are easier to read**: they lead with the point, suggest three questions to ask next, and Save to note keeps an answer as a Doc.
- **Memory by card**: a card you have not answered yet waits until the day after you kept it, and an early right answer no longer pushes it further out.
- **Ideas from the whole text**: a long chapter or transcript now yields ideas from its end as well as its opening.
- **Slides from your other Mac**: slides captured on one Mac show on the other.
- **Suggested models stay current**: each Suggested list moves to a lab's newest release on its own.

## 0.108.0 (build 174) — 2026-09-30

**Highlights:**
- **Bring a Gemini Notebook in as a Project**: paste a notebook's link and its sources, chats and notes come into your library, the chats kept as chats and the notes as Docs. An assistant can do the same over MCP.
- **Your day is your Mac's Calendar**: the Planner is gone, the chip at the bottom left shows today's calendar, and a chat plans your day by adding events to it once you agree. The chip's popover lists today's events, joins a Teams, Zoom or Meet call and starts a bout; "Plan your day?" asks on mornings your calendar holds nothing you planned; and ForeverLM never changes an event other people are on. Google Calendar accounts now come through the Mac's Calendar (add them in System Settings › Internet Accounts), and a Teams or Outlook work calendar reaches it the same way, as a Microsoft Exchange account, or as a subscribed published calendar. Learning bouts and the Activity log stay, and tomorrow's memory review is still prepared in the evening; it no longer waits for *Shutdown complete*.
- **Find on YouTube finds a podcast episode whatever its upload is called**: it reads the videos the episode's own page links and the show's channel before it searches, and an assistant can do the same over MCP.
- **Add an Exchange account from ForeverLM**: Settings › Plugins › Calendar opens Internet Accounts to sign in with Microsoft Exchange, and a calendar added after you chose yours shows until you untick it.
- **Walkthroughs read like a textbook**: every card explains in plain words, step by step, a question you miss in a walk comes back in your memory review, a card shows the work it cites, and drawn pictures reach your other Macs and your phone.
- **Sources listed by name, once**: a chat reply that lists sources shows each one's thumbnail, title and byline in a single list, not a row of numbers over a second list.
- **The Reader scrolls again, and long transcripts stay smooth**: an article scrolls and takes clicks, and an hour-long transcript open in another pane no longer freezes the app.
- **A call right after the standup joins it**: a reconnect in your personal meeting room files into the standup's session, even when the standup's recording was stopped early.

## 0.107.0 (build 173) — 2026-09-29

**Highlights:**
- **Side chat in the Reader**: select words in any reader and ask about them in a popover beside the passage, without starting a chat.
- **Rewrite a Doc section by section in one chat**: the next passage you highlight joins the chat already working on that Doc.
- **An assistant's edit lands while you type**: a chat, Claude or Codex editing a Doc no longer fails because you changed another part of it.
- **Figures keep their top**: a figure's crop no longer loses its panel letters, legend or header band under a short running head.

## 0.106.0 (build 172) — 2026-09-29

**Highlights:**
- **Goals and Ideas live under Artifacts**: each is a tab of the Artifacts home, and any two kinds of artifact, Docs and Ideas say, open side by side.
- **Docs rewrite on a model you choose**: the ForeverLM mark in Edit with AI picks it, and a picture an assistant puts in a Doc now shows there.
- **A pinch zooms where the pointer is**, in every reader, so the words under your fingers stay put.
- **A day has one plan**: the Planner's numbered columns are gone, and a redraw changes only what is still ahead.

## 0.105.0 (build 171) — 2026-09-29

**Highlights:**
- **Walk through a YouTube video**: each step of a talk's walkthrough holds the video at its moment while you read, and play hears it from there.
- **Connecting an assistant works on a new Mac again**: setting up the MCP address uses your own Apple sign-in.
- **The Sources tab bar shows its ⋯ only when some source types have no room.**

## 0.104.0 (build 170) — 2026-09-29

**Highlights:**
- **Ask about the moment of a video**: typing a question in the chat beside a YouTube video pauses it, and the answer is about what is on screen and what was just said.
- **Your question shows the moment it was asked at**, with the frame the answer read; a click plays the video from there.
- **A slide search finds the slide its words were said over**, even when they were not said together.

## 0.103.0 (build 169) — 2026-09-28

**Highlights:**
- **An EPUB book scrolls as one book**: past a chapter's end the next one follows, on the Mac, iPhone and iPad, and the Reader's title and position follow the chapter you are in.
- **Contents lists every chapter of an EPUB book and jumps to it**; on the Mac, Find searches the whole book, and its contents page and endnote links scroll to what they name.
- **Highlights on iPhone and iPad land on the words you marked**, in articles as well as books.

## 0.102.0 (build 168) — 2026-09-28

**Highlights:**
- **No YouTube rabbit hole**: a YouTube video plays alone everywhere in ForeverLM, on the Mac and in Web Studio, and YouTube's feed, channels, search and recommendations never open.
- **Checkpoint quizzes fall where a topic ends**, and a quiz answer's slide says which moment of which lecture it comes from, once.
- **A chat keeps its reasoning effort**: a reopened chat takes back its effort and speed, and a new chat starts on the effort you last picked.
- **Settings › Billing is just your plan**, with cancelling in one place; your key, Free mode, spending and activity are the new AI Usage pane.
- **Every model pane lists models the way Chat does**, with a search over all of OpenRouter; each Chat model has a Choose provider button, and each provider shows its country's flag.
- **A paper import turns away a PDF that is some other paper**, over MCP, in the Studio and from the AI browser.
- **The Planner opens from the Now chip**, which shows the day's schedule first, and Settings shows how much iCloud ForeverLM uses.

## 0.101.0 (build 167) — 2026-09-28

**Highlights:**
- **A quiz's pictures are placed by ForeverLM**: each question's picture and its answer's picture show where they belong, and a chat never shows a picture this Mac does not hold.
- **Older video transcripts are held to their captions too**: what the formatter left out goes back, and what it repeated or made up comes out, in every library.
- **Every chip on an Idea or Goal row reads as itself** to VoiceOver.

## 0.100.0 (build 166) — 2026-09-28

**Highlights:**
- **Find directions toward a goal**: ForeverLM searches the literature and the web from a Goal, a Project or an Idea and proposes a handful of directions, each with its papers, the case against it and the cheapest test. Pursue one or set it aside, and the next search learns from your answers.
- **Free literature search in every chat**: PubMed in about a second, with abstracts, DOIs and free full text, even on free models.
- **Setup recommends a set of models**: chat on an open-weights model run only by hosts in the US, and background work on free models with a cheap backup.
- **Settings › Chat is a list**: one suggested model per maker with its logo, price and speed, then every OpenRouter model by maker.
- **A quiz's Rewatch opens where the lecture says the answer**, and a formatted video transcript keeps what the video says, with every caption time on its words.
- **A quiz waits for your answer to be graded** before it moves on, and a chat shows only pictures that exist.

## 0.99.1 (build 165) — 2026-09-28

**Highlights:**
- **A figure is cropped to its own drawing**: walkthrough cards, quiz pictures and connected assistants show a paper's figure without the legend above it, the column of text beside it or the other figures on its page.
- **A figure sits on the page that shows it** when its legend is printed under another figure, overleaf, or behind a watermark on every page.
- **A quiz's lecture slide is shown fully built**, as it stood before the next slide came up.
- **Zoom meetings read the same way**: every session in a meeting folder is titled by its day and names who was there, and a recording nobody spoke in is not filed as a meeting.

## 0.99.0 (build 164) — 2026-09-28

**Highlights:**
- **A figure is shown from its own page**: walkthrough cards, quiz pictures and connected assistants show a paper's figure even when its legend is printed on another page, or pages away, instead of the text around the legend.
- **The side chat reads the paper**: ask about words in a reply and the answer comes from the chat's sources, in a popover that stays open until you close it.
- **Overnight tasks try hard before they fail**: a scheduled task falls back to the Chat model's backups, tries again later on the same receipt, and can keep the Mac awake while it is plugged in.
- **A slow free model offers a paid one**: after 20 seconds with no answer, a line under Thinking offers a paid model, or Don't ask again.
- **Billing names the model behind every row** of AI activity, and shows how many free-model requests your OpenRouter key has left today.
- **"Plan your day?" waits in the sidebar's footer**, and the Reader's title has a grip that drags the source into the chat beside it.

## 0.98.0 (build 163) — 2026-09-27

**Highlights:**
- **Every OpenRouter image and video model, in Settings**: Settings → Images and → Videos list every model OpenRouter serves (46 image and 25 video models today, new ones appear on their own), grouped by maker with OpenRouter's price on each card.
- **Every speech and transcription model, too**: Read Aloud and dictation offer every OpenRouter speech and transcription model, each priced in the unit OpenRouter bills it by.
- **Everything goes through OpenRouter**: pictures, explainer clips, voices and transcription all run on your OpenRouter key, or through ForeverLM on a comped account or a balance bought before.
- **A chat keeps every answer with its own reply**, even after a turn was cut short, and a quiz's Skip is a small icon beside copy; the thumbs are gone.
- **An assistant's work popup can be tucked away** into a small chip and brought back, and adding pictures to quizzes shows how far it has got.

## 0.97.0 (build 162) — 2026-09-27

**Highlights:**
- **Courses on the iPhone**: each course opens its page, with the Mac's checks, locks and quizzes, and a quiz finished on either device opens what follows on both.
- **Quiz questions can be skipped**, a finished quiz's missed questions can be answered again to raise the score, and a finished quiz opens the rest of the course whatever its score.
- **A course's lectures are named for what they teach**, after a playlist import or from the course's menu, and quizzes ask only about the content, never the course's logistics.
- **A course can be shared with a team**, and each teammate takes it on their own.
- **A quiz question can show any picture**: a lecture's slide, a reading's figure, or one drawn for it, and a quiz aims for a picture on every question it helps.
- **A quiz taken in Claude or ChatGPT is saved answer by answer**, so one stopped halfway keeps what was answered.
- **An assistant's paid jobs show in the window with a Stop button**, and `cancel_ai_work` stops them from the chat; a long job no longer holds up the assistant's other calls.

## 0.96.0 (build 161) — 2026-09-27

**Highlights:**
- **A watched video can be marked not watched** from its row's menu, the Reader and its course page, and the mark holds on every Mac.
- **A paper's title keeps the Greek letter its PDF lost**: a DOI's registered title restores it, for new imports and for papers already stored.
- **An article's author is a name, never a piece of its page's head**, and the stored authors that were not names are cleared.
- **A lecture's cited textbook is matched on the shelf**, a slide that prints only a DOI is kept as a citation, and the web lookup has room to answer.

## 0.95.0 (build 160) — 2026-09-27

**Highlights:**
- **Courses have a home of their own in the sidebar**, laid out like Khan Academy: a page per course with a card per lecture, its video, readings, notes and quiz, and **Continue** at the top.
- **A quiz you haven't passed holds back the lectures after it**: three in four right opens them, a pass is kept through retakes, and a video that would play on into a locked lecture offers the quiz instead.
- **Everything done in a course carries the same green check**, finished rows are drawn lighter, and the next thing to do is tinted.
- **Quiz answers are graded on the chat's own model**: a basically right answer counts as right, and a half answer gets one short follow-up before a grade.
- **The side chat over selected words is big enough to read in**, and grows as its answer streams.
- **A Background model can list up to ten backups**, a lab's models sort newest first, and Setup asks whether meetings stay on a paid model.
- **Settings says when macOS has ForeverLM's notifications turned off**, with a button to the switch.
- **Catalog titles read H₂O₂ and K⁺**, not their HTML tags, everywhere.
- **A morning with no plan asks "Plan your day?"** from the window's corner.

## 0.94.0 (build 159) — 2026-09-27

**Highlights:**
- **Quizzes ask about a lecture's readings too**: the textbook pages planned for a lecture, and any reading filed under it, get questions of their own after the video's, each naming its page, and a miss links back to that page.
- **Every point of a lecture gets a question**: the writer first lists every key point and fact of the video, and any point it leaves without a question is asked for again before the quiz is saved.
- **Quiz questions can show the slide they are about**, above the question or with the answer, and a finished quiz reopens on its results instead of starting over.
- **A chat about a lecture knows the course's quizzes** and links the one written for it, instead of making up questions of its own.
- **Finding a lecture's papers no longer imports them**: you see what the lecture cites first, then add the ones you want; a slide in the chat lists the papers read off it, to open or add.
- **A cited paper with no matching record can be looked up again** with **Find**, which now also resolves credits that print no title, like "Szeto et al., Br J Pharmacol, 2014".

## 0.93.0 (build 158) — 2026-09-27

**Highlights:**
- **OpenRouter's Free Models Router is back, and Free mode recommends it**: it sends each request to a free model that is up, so it fails less often than any single free model, and it can never land on a paid one.
- **A model whose test run failed stays in the pickers**: choosing it runs the test again, and a newly picked model shows in the composer at once, with no "Testing …" line.
- **Monthly and Yearly start with a 30-day free trial**, up from a week, and nothing is charged if you cancel before day 31.
- **Setup explains OpenRouter**: make an account, add $10 of credits, ForeverLM adds nothing to token prices, and the models' terms are yours, with a link to OpenRouter's privacy settings.
- **Background models have their own Settings pane**, which recommends free models for background work except meetings, whose transcripts may be private.
- **Deep Research runs on the chat's model**, not the Background model, and a free model that starts costing money now always moves to another free one.

## 0.92.0 (build 157) — 2026-09-27

**Highlights:**
- **A Teachable course imports with its transcripts**: sign in to the school in ForeverLM's browser and paste a lecture link, or ask your assistant for the whole course. Each transcript is made from the lecture's audio.
- **A course quiz opens on question 1 at once**, straight from the stored quiz, instead of waiting for the tutor.
- **A quiz's tutor knows the lectures' planned readings**: a missed question links the reading that explains it, and the tutor can summarize the planned pages.
- **A busy grading model is retried**, and if it still fails the tutor offers to switch it.
- **Free mode needs a ForeverLM plan**: with a plan, it keeps your key to OpenRouter's free models so nothing is charged.

## 0.91.0 (build 156) — 2026-09-26

**Highlights:**
- **A course's quizzes show again after a relaunch**: they were always saved, and now the course reads them the moment the app opens.
- **Generate plans a course with you in the chat**: it proposes modules and sources, revises them with you, and builds the course when you say so. `/course` starts it from any chat.
- **A module can get an explainer video**, made after you confirm its price and filed under that module.

## 0.90.0 (build 155) — 2026-09-26

**Highlights:**
- **Monthly and Yearly start with a free week**, signed up for with a card at checkout and never charged when cancelled in time, and the pricing says that free models make ForeverLM free.
- **If you cancel, you can say why**: Cancel Plan… asks a few optional questions, and Keep My Plan takes a cancellation back.
- **Setup can start in Free mode, with no plan**: your key runs only OpenRouter's free models, and nothing is ever charged to it.
- **A course quiz is taken in the chat**, as a problem set from recall to challenge, and one left halfway is picked up where it stopped.
- **Quizzes are named by their topics**, with a symbol and a picture on request, and a course's papers sit under their lecture.
- **Background work falls back on up to two backup models** when its own model cannot answer.
- **Models are chosen right in Settings**: Chat, Images and Videos pick from cards, and a pick under test shows on the card.

## 0.89.0 (build 154) — 2026-09-26

**Highlights:**
- **A course is one path of things to do**: lectures, readings, problem sets and quizzes alternate directly under it, the Lectures folder is gone, and a quiz row is the size of a lecture row.
- **The daily review card asks one question at a time** and takes the answer right under it, on every day's review.
- **What's New reads as an update beside your own note**, not as a comment written over it.
- **Chat on a passage opens a new chat even right after a relaunch.**
- **Each task can choose which host runs its model**: in Settings › Chat › Choose Models…, pick Automatic, Cheapest, or one host by price, speed and precision.
- **A model you choose is tested on the spot**, and pickers hide only the models that failed a test run.

## 0.88.0 (build 153) — 2026-09-26

**Highlights:**
- **The memory review is organized by topic**: the planner groups the day's ideas across sources, each topic is one question graded against all of them, and the card shows which ideas came back.
- **Courses can be laid out Khan Academy style**: Write Quizzes puts a practice quiz after every lecture, checkpoints along the way and a course test at the end.
- **A course can read along with a textbook**, with the sections worth reading chosen for where you're coming from.
- **What's New on a passage**: highlight a claim in a book or paper and a Deep Research chat writes what has been published since onto the highlight, with the papers ready to add.
- **Setup asks which models you want**, and background work starts on a free one.
- **Keyword search finds Δψ** and every other keyword the text spells in another case or with a ligature.

## 0.87.0 (build 152) — 2026-09-25

**Highlights:**
- **A video can quiz you while you watch**: turn on Quiz me, and it pauses at the end of an idea to ask about it.
- **A course alternates lectures and quizzes**: a Quiz row after every lecture asks about it.
- **The chat shows slides again**, and can capture any moment of a video.
- **Every model choice sits under AI Models in Settings**, with Images and Videos back.

## 0.86.2 (build 151) — 2026-09-25

**Highlights:**
- **A citation card you click stays open**, so Add to Library can be clicked.
- **Google Docs go dark with the app.**
- **Asking what you watched today shows each video in the chat.**

## 0.86.1 (build 150) — 2026-09-25

**Highlights:**
- **A citation in a paper you added shows its reference card.** Hover or click a superscript in a PDF in your library, or among a Project's files, to read the reference and add the cited paper.
- **When a course plays on to the next lecture, the Reader follows it**, with that lecture's title, transcript and notes.
- **Extract papers is offered on every YouTube video**, course lectures included.

## 0.86.0 (build 149) — 2026-09-25

**Highlights:**
- **AI runs on your own OpenRouter key with a Monthly, Yearly or Lifetime plan**, billed by OpenRouter at cost.
- **A parent's plan covers the family**, and parents can assign sources for their children to learn.
- **Setup asks which model background work runs on**, and every background task can run on a free model where one can do it.
- **Highlights and notes from Zotero and PDFs come in as ForeverLM highlights.**
- **Clicking a citation in a PDF shows its reference card in place.**
- **An empty chat suggests what to read next from your recent reading.**

## 0.85.6 (build 148) — 2026-09-25

**Highlights:**
- **EPUB books open with their illustrations on your other Mac**, instead of as plain text.
- **Workspaces moved to View ▸ Workspaces.**
- **Setup shows ForeverLM answering from your library inside Codex.**

## 0.85.5 (build 147) — 2026-09-25

**Highlights:**
- **The model picker opens above the composer** instead of running off the bottom of the window.

## 0.85.4 (build 146) — 2026-09-25

**Highlights:**
- **Book chapters open their text** on a Mac the book's file never reached, instead of a blank page.
- **A Goal's details wrap whole** in a narrow pane.
- **A walkthrough opened in a new chat shows its card** instead of the welcome screen.

## 0.85.3 (build 145) — 2026-09-25

**Highlights:**
- **A freshly written explainer stays on screen** instead of falling back to "No Content".

## 0.85.2 (build 144) — 2026-09-25

**Highlights:**
- **Explain opens the explainer it just wrote**, instead of an empty Reader.

## 0.85.1 (build 143) — 2026-09-25

**Highlights:**
- **Wide equations in a chat fit the column** instead of running off its edge.
- **Clicking an animation on the Artifacts home opens it.**

## 0.85.0 (build 142) — 2026-09-24

**Highlights:**
- **Settings is eight panes**, and everything that left the window can still be changed from chat.
- **Billing is four cards**: plan, your own key, balance and limits.
- **Each course shows whether you've finished it**, with a ring that fills as you finish lectures.
- **X bookmark sync spends far less of your X API credit.**

## 0.84.0 (build 141) — 2026-09-24

**Highlights:**
- **Setup does the work in seven screens**: Full Disk Access first, then podcasts, your Reading List and your papers set up for real, and everything else under More sources.
- **Choose which podcast shows to keep, hide or leave out** before anything is imported.
- **Bring your Reading List in whole, the last 30 days, or only new saves**, and your Zotero library in one click.
- **Background clean-up retries busy models and waits out rate limits**, so imports on free models get through.
- **Free mode keeps you on OpenRouter's free models**, on the Mac and the iPhone.
- **Memory reviews are dealt as cards**, and images can be renamed.

## 0.83.0 (build 140) — 2026-09-24

**Highlights:**
- **Write your own skills.** Settings → Skills holds instructions for work you ask for often. Chat uses one when your request matches it, and `/name` calls one directly; a SKILL.md from Claude or Codex imports as it is.
- **Every walkthrough card has a picture**, and an animation gets a card of its own instead of sharing one with a figure.
- **A walkthrough card can take the whole pane**: the figure large, the point in large type, one Next.
- **Chat knows what you have open beside it**, so "the article I have open" means the one on screen, not the one attached.
- **Background AI asks before re-running your whole library**, can stop at a daily limit, and prepares Listen only when you listen.
- **Paywalled papers find their free copy** through PubMed Central and open repositories.

## 0.82.0 (build 139) — 2026-09-23

**Highlights:**
- **A crash in 0.81.0 is fixed.** Build 138 quit a few seconds after launch while it located a paper's figures; if you are on 138, take this update.
- **Hover a citation number in a PDF to see the reference.** Click the card to open the cited paper, added to your library first if it is missing.
- **Walkthroughs leave the chat.** Cards no longer post messages, progress follows you across devices, and a missed question becomes a Memory target.
- **A question asked on a passage shows that passage** in its chat bubble, in a new chat.
- **Activity gets a By source layout** and opens on the first card.

## 0.81.0 (build 138) — 2026-09-23

**Highlights:**
- **ForeverLM is free.** An optional plan ($10 a month or $129 lifetime) lets you use your own OpenRouter key and buy AI balance without the 10% margin.
- **Start free with OpenRouter's free models.** Connect OpenRouter in Setup and chat and background work use its free models.
- **Setup asks which AI subscription you already pay for.** The last step then shows that app's own instructions for using ForeverLM from it.
- **Thinking streams in full, then folds away** into a "Thought for …" row when the answer arrives.
- **Papers keep their methods.** A paper is cleaned from its whole PDF, and sections printed after the references stay; your library is re-cleaned in the background.
- **Walkthrough cards sit above the chat**, and the paper beside it stays clear.
- **The reader and the Browser follow one set of page rules**, so a PDF on a paper's page attaches from either.

## 0.80.0 (build 137) — 2026-09-23

**Highlights:**
- **A walkthrough teaches the paper's argument in chapters.** It sets out the argument first, then writes chapters that each end on a "You can now say" card.
- **Four kinds of question.** Recall, Think first, Predict (the figure stays hidden until you guess) and Find it (click the panel on the page).
- **One point a card, with Say more chips** under a point that has more to it.
- **Walkthroughs play on the iPhone** as a deck of cards to swipe through, and the phone can write one, chat on a card and grade your answers.
- **A reader link can open in a new Browser tab**, and Back returns every page to where you left it.
- **While a chat is thinking, its status line quotes the model's own reasoning.**
- **Drop a source on a Planner block** to add it to that block's reading.

## 0.79.0 (build 136) — 2026-09-22

**Highlights:**
- **A new setup.** It opens on the story of a day's information, says what ForeverLM does beside short recordings, then walks each step in order with a recommendation for every choice.
- **Connect OpenRouter by signing in.** Setup and Settings → Billing bring back a key billed to your own OpenRouter account; a pasted key is checked before it is saved.
- **Bring your library with you.** Setup imports a reference manager's papers or a read-later app's articles once, and asks which browsers' Reading Lists to import.
- **Walk Through opens its own chat**, and each card's conversation stays with that card.
- **Walkthrough cards float over the paper** when it is open in a Reader; close them to read, and Next brings them back.
- **A chat explaining a figure outlines it in the paper beside it** instead of showing a crop.
- **The model picker shows each model's speed** beside its price, with a link to its OpenRouter page.

## 0.78.0 (build 135) — 2026-09-22

**Highlights:**
- **A walkthrough plays as a deck of cards.** Each step is a card above the chat with the figure panel cut from the paper, its points one click at a time, and dots to jump between cards. Questions asked on a card stay with that card.
- **Question cards check what you remember.** Recall the answer, show it, then say Forgot or Remembered; the result is saved with the chat.
- **The chat can see what you have open**, so "summarise this" means the paper in the pane beside it.
- **Your own OpenRouter key films with six more video models**: Wan 3.0 Prime, Wan 3.0, Wan 2.7, Kling 3.0 Pro and Standard, and FLUX.3 Video.
- **Bought balance carries a flat 15% margin, and your own OpenRouter key is billed at cost.**
- **Sign in with Apple works on a Mac account whose browser is Safari.**
- **A CarPlay quiz starts with a question, not a long silence.**
- **An update installed from another account on this Mac asks for a restart**, not a second install.
- **GPT Image 1.5 and the Gemini overnight read-aloud are gone.**

## 0.77.0 (build 134) — 2026-09-22

**Highlights:**
- **A walkthrough shows one sentence a click.** Each Next adds one point, and the outline on the figure moves to the panel that sentence names. Earlier steps fold to a line each.
- **The Planner and what you actually did are two views.** The Planner draws only the plan; the new Activity view shows the day's sittings on a clock, and the two can sit side by side.
- **The Planner offers to plan an empty day.** Once a day, a day with nothing planned asks "Plan your day?", and asking a chat to plan your day opens the Planner beside it.
- **History is time you actually spent.** Settings → History lists time blocks you read, listened or watched, and no longer counts a memory review's candidates as reviewed.
- **A book's Contents lists each chapter's sections.** The chapter you are reading opens expanded, and a click on a section goes straight to its page.
- **Every Settings control can be changed from chat.** Ask the chat, or Claude or ChatGPT, to change a voice, the image style, a plugin connection or a team name.
- **You choose where your library lives.** Setup opens with a Storage step: sync through iCloud, or keep everything on this Mac. ForeverLM says when iCloud is full.
- **Sites and animations live in your library.** Nothing is on the web until you publish it.
- **Every picture a chat draws is kept under Artifacts.** A revision edits the previous picture instead of redrawing it.
- **Your own OpenRouter key pays for everything OpenRouter serves**, including voices, transcription, images and video. New accounts start at a zero balance.
- **Chats on Gemini work again**, and chat can list a show's episodes or an author's papers.
- **Team settings are their own Settings**, and a team library still lists all your own sources.
- **The model menu shows each maker's logo**, and Grok 4.7 leads the xAI models.

## 0.76.0 (build 133) — 2026-09-21

**Highlights:**
- **A citation can open a book at the page.** The text a PDF hands the chat now marks each page, so a reply that cites a passage of a book chapter or a paper can name its page on the link. The Reader opens that page even when it cannot find the exact words, and a claim about a whole page or a figure can cite the page alone.
- **A course imports in minutes, not hours.** Formatting a lecture's captions sent the model one sentence at a time — some 370 calls a lecture. It now sends five.
- **"Open Link in New Window" works on a chat citation.** The context menu on a citation or a Sources row opens the source in a window of its own, or in any other open window, and "Open Link" opens it in the Reader beside the chat.
- **A figure step repeats the sentence in which the authors cite the panel.** Every figure step of a walkthrough quotes the paper's own sentence about that panel, found in the paper's text.
- **A highlight's card hangs below the mark, not over it.** The comment card anchors to the marked words instead of the pointer, so it no longer covers what you just marked.
- **The Planner draws nothing over anything else.** A short block prints no line it has no room for, and a sitting under 22 points is a bar; deleting a sitting asks no confirmation.
- **The course-import banner can be hidden**, and the course's sidebar row keeps spinning until the import is done.
- **A passage quoted from a reply reads as the reply showed it**, not as TeX.

## 0.75.0 (build 132) — 2026-09-21

**Highlights:**
- **A walkthrough makes one point a step.** A figure step is about one panel, which the Reader outlines while the step reads it; a step that sets up or sums up talks in the chat and marks nothing; bodies are short and a walk runs ten to thirty steps. Write Walkthrough Again gives a paper the new shape.
- **The chat follows the walk.** Back, Next and the strip's jump bring that step's row to the top of the chat, the current step's kicker draws in colour, pressing a panel letter says what that panel shows, and the strip's × leaves the walk with the steps kept in the chat. The wait before a step is named instead of blank.
- **A memory review asks a chatted-about source only what you chatted about.** A source in the review only because you discussed it is graded on the ideas that conversation reached; the rest is context the tutor never asks or grades. The tutor is told how far into a source you got, and a source's contour is graded once.
- **Figure titles are whole again.** A figure's caption is read as its printed paragraph, so a walkthrough step's figure title no longer stops where the column wrapped, and a panel's caption reads across the line breaks. Papers are re-indexed on use.
- **Science and medRxiv PDFs.** Science's red PDF button now attaches the PDF. The reader no longer sends its own request for a PDF the pipeline is already fetching, and waits out a publisher's HTTP 429 instead of showing it.
- **The chat header has a ⋯** with Open in Other Window and Copy Link, so a chat open in front of you no longer has to be found in the sidebar first.

## 0.74.1 (build 131) — 2026-09-20

**Highlights:**
- **An explainer goes through the paper's figures.** The spoken explainer of a paper now reads its figures, each named as the paper names it, and tells the findings through them in the order the argument uses them, so a listener with the paper open can find the panel being described.

## 0.74.0 (build 130) — 2026-09-20

**Highlights:**
- **The Planner draws the log inside the plan.** One time column: a block is a frame, and what the app saw you do is drawn inside the block it fell in, or between blocks when it was unplanned. A block's foot counts the minutes inside it and, for a block left open, offers Done and Skip.
- **No more "Running late".** A block past its end says running long while it may still be going, and "Not closed out" once it cannot be.
- **Full-page figures are found.** A paper figure that fills its page, with the caption opening the next page, is indexed on the page it is printed on, so walkthrough steps outline the figure rather than an empty strip. Papers are re-indexed on use.

## 0.73.1 (build 129) — 2026-09-20

**Highlights:**
- **The walkthrough writer is shown what an earlier look at each figure saw.** A figure with a stored vision analysis now hands that reading to the writer beside the caption and the words printed in the figure, the same account the animation drawer receives, so a figure step and its animation describe the picture from one reading of it.

## 0.73.0 (build 128) — 2026-09-20

**Highlights:**
- **A stretch of reading ends in a review.** After half an hour or more of reading, listening or watching that you then put down, the Planner draws a short **Review:** block for exactly those sources on the next free quarter hour and asks *Review what you just read?*, with **Review now** on the notification. Once per stretch, never for what you already reviewed; off under Settings → Appearance → Planner → Review what you read.
- **The Planner's clock draws your day.** Settings → Appearance → Planner → Your day sets the first and last hour the clock draws, six to midnight unless you change it; the setting follows your account, and a block outside the hours still widens the clock to hold it. `set_planner_settings` takes `day_start_hour` and `day_end_hour`.
- **A meeting's block asks what you want to talk about.** Where a meeting is — its Zoom or Meet link, or its room — now lives in its own field, drawn as the Join button or a room line, so the notes are yours: on a meeting the field asks *What do you want to talk about?*, a fresh agenda for each occurrence.
- **A click on a Goal opens the Goal.** The Goals tab's row opens one sheet with **Chat about it** and **Quiz me on it** first, then everything the row says, editable, with Mark done, Archive and Delete in the footer.
- **A Goal's chats.** File a chat under a Goal from the sidebar's Move to Project menu or over MCP; the Goal row shows *N chats* beside *N sources*, and the Goal editor lists them.
- **The Artifacts home is a gallery of pictures.** Every card leads with a picture of the thing — a site or animation photographed at its address, a film's poster, a doc's opening lines — and the kind tiles are filter chips on one row with the search.
- **Hidden chats live behind a right-click.** The standing *Hidden (n)* row is gone; right-click the **Chats** header to show or hide them.

## 0.72.0 (build 127) — 2026-09-20

**Highlights:**
- **Tomorrow's memory review is ready before the morning.** When you mark the day *Shutdown complete*, ForeverLM closes the day for memory: it folds the day's chats into what it knows about each source and prepares tomorrow's review, so it is waiting on your Mac and your phone. Miss the shutdown and it runs at an evening hour you pick in Settings › Memory (22:00 by default), and the morning still catches anything left. **Close the day now** and `close_day` do it on demand.
- **Highlight a figure and chat about it.** Drag over a picture in an article and the same bar appears as over words: Chat puts the figure itself in front of the model, and Highlight outlines it and keeps it with your notes. Over MCP, `create_source_highlight` takes an `image_url`.
- **Ideas: jot a thought down before it has a date.** A new Ideas tab under Goals holds a sentence, a note, and links to the sources, chats and Docs it draws on; **Make this a goal** turns one into a Goal. Six `*_idea` tools match it.
- **The Planner is the clock alone.** The side panel is gone from the Mac; **Shutdown complete** sits in the header, and once the day is shut it opens **Reopen the day** and **Plan tomorrow…**.
- **Artifacts is one row.** Click Artifacts for a page of Docs, Sites, Videos and Animations tiles, each with its count, above everything recent.
- **A removed folder leaves the list at once.** The "1 hidden" footer no longer counts something you just removed while its Undo is still showing.

## 0.71.0 (build 126) — 2026-09-20

**Highlights:**
- **Change a Goal's deadline from its row.** The date on an open Goal is a button, and **Change Deadline…** is in the row's menu; both open a popover with the same choices as **Set a goal** — Sunday, in two weeks, or a day on the calendar — and **Set deadline** moves only the date. An assistant does the same with `update_learning_goal` and `end_date`.
- **Delete a sitting from the Planner's clock.** Right-click any sitting on the day's log for **Delete…**: it asks once, then takes that sitting off the log while the day's blocks and your sources stay. Over MCP, `get_day_plan`'s log now names each span with `activity_id` and the new `delete_day_activity` forgets one.
- **Articles added from the Reader are named by their headline.** Add to Sources used to file a post under its site's name or with the publisher tacked on ("… — Amplify Partners"). The page's own title, social title, site name, first heading and structured headline are now read together, and the article is named by the headline its author gave; a title you typed yourself is never replaced.
- **A publisher's PDF viewer page attaches the PDF it shows.** A link such as JCI Insight's `/pdf` page opens a web viewer rather than the file; instead of "Failed to read PDF content", ForeverLM now reads the page for the PDF it embeds and attaches that.
- **The passage a chat is about stays at its top.** A chat started from highlighted text shows those words under its title, with the source's name beneath; click the row to open the source in the Reader at that passage.

## 0.70.0 (build 125) — 2026-09-20

**Highlights:**
- **A Zoom recording only Zoom can convert is yours to decide about.** When a meeting ends before Zoom converts its recording, or Zoom was quit first, the raw files stay in Zoom's folder and ForeverLM cannot read them. ForeverLM no longer opens them in Zoom on its own, which put Zoom's unknown-source warning on your screen at every launch. Instead the Meetings tab and Settings › Sources › Zoom Transcripts list each waiting recording with **Convert in Zoom**, your own double-click made once, after which ForeverLM files and transcribes the result, and **Ignore**, for a meeting that did not happen. An assistant can do the same with `list_unconverted_zoom_recordings` and `resolve_unconverted_zoom_recording`.
- **A paper you already have opens from the library.** Clicking a web citation to a paper the library holds, under whatever address it was saved, opens the saved copy with its notes and reading position instead of a publisher's page about it. A PubMed page that turns out to be a saved paper swaps to it once it has loaded, and the Reader's **Add to Sources** button over a page you already have reads **View in Sources** and opens it.
- **"Set up a goal" always makes a Goal.** An assistant asked for a goal without a date now proposes a deadline and confirms it, rather than filing the goal as a Project's open question.

## 0.69.0 (build 124) — 2026-09-20

**Highlights:**
- **A chat saved from Claude Code is the whole chat, word for word.** An assistant working in Claude Code can hand `import_review_chat` its own session file instead of retyping the conversation: pass `transcript_file` with the session id and ForeverLM reads every message as you saw it — your questions, including one sent mid-turn, the assistant's full answers with their tables and source links, and the times each happened. Calling again after each answer brings the saved chat level with the file, and a chat that was saved as a summary is repaired the same way. Source links in the saved chat open as cards when you reopen it.
- **A generated course's schedule is a Goal.** `generate_course` with `schedule_start` no longer fails with "Project not found": the schedule is a Goal tagged to the course's open-ended Project, so the course's dated pacing and its source pool are the two records the Goal/Project split intends.

## 0.68.0 (build 123) — 2026-09-20

**Highlights:**
- **Reorder your Goals by hand.** Drag a Goal onto another row to put it there, or use **Move Up** and **Move Down** in its menu. The order you make stays whatever the deadlines do, a Goal set afterwards reads by deadline below the ones you placed, and **Sort by deadline** brings the deadline order back. An assistant can do the same with `reorder_goals`, and `list_goals` reads your order.
- **Chats about sources are saved as they happen.** An assistant connected through the plugin now keeps every conversation about a paper, chapter, article, podcast or meeting as a chat in ForeverLM from its first answer, appending each reply as it goes, so nothing is lost when a conversation stops before it ends.

## 0.67.1 (build 122) — 2026-09-20

**Highlights:**
- **The enlarged figure is as sharp as the page.** Clicking a walkthrough's outline now opens the figure rendered for your screen, so it no longer looks softer than the PDF zoomed in.

## 0.67.0 (build 121) — 2026-09-20

**Highlights:**
- **Always generate audio for explainers.** **Explainers** is a new switch beside Articles, Papers, Books and Courses under Settings &rarr; Read Aloud &rarr; Automatic audio, on the Mac and the iPhone. An explainer is saved as an article-typed source, but it has a switch of its own, so narrating every explainer never means narrating every article. With it on, an explainer's audio starts the moment its script is written — from the Reader's Explain button, the source's menu, or an assistant's `generate_explainer` — with your selected voice and no cost question. The whole card can now be read and set from an assistant with `get_automatic_audio_settings` and `set_automatic_audio_settings` (`kind: "explainer"`).
- **The Planner's side panel says less and offers more.** Goals the day has no block toward fold into one line, *5 Goals due today, none on the clock*, with **Draw blocks** opening the redraw toward them; a Goal on the clock, or due another day, keeps its row. This week folds its absences into *9 Projects got no time* once they outnumber the planned rows, and a meeting the calendar drew counts toward the Project its series belongs to. Running behind offers **Done** and **Skipped** for a block over by more than its own length instead of fifteen more minutes. `list_goals` and the rail now agree on the days a Goal has left.
- **Animations can be walked through, and a walkthrough step can show a saved animation.** **Walk Through** on an animation in the Animations pane opens the chat beside it and plays the animation's walkthrough one step a message; each step pins the animation to one of its own steps, so the drawing follows the explanation the way a paper's figures do. Any walkthrough's step can also show a saved animation at a chosen step and conditions instead of carrying its own HTML. Over MCP, `get_walkthrough`, `save_walkthrough` and `delete_walkthrough` take `animation` in place of `source_id`, a step takes `animation`, `animation_step` and `animation_conditions`, and `list_animations` reports `has_walkthrough`.
- **Click a walkthrough's outline to see the figure enlarged.** The pointer over the blue outline a step draws on the page is the zoom-in cursor, and a click opens the outlined panel or figure large, titled by the figure's printed title.
- **Opening an animation no longer moves it to the top of the list.** Clicking an animation, a Claude artifact or a Codex site in its list used to save a fresh text copy of the page as it drew — an animation's caption and clock differ every time — which dated the record and re-sorted it to the top. An open now fills only an empty text copy; one that exists stays as it was until you choose **Refresh Text Copy**. Google Docs keep following their export.

## 0.66.0 (build 120) — 2026-09-20

**Highlights:**
- **A walkthrough plays in the chat beside the Reader.** **Walk through** opens a chat on the paper (or joins the one already about it) and shows the first step as a message: the explanation, the panel it is about enlarged, and above it the figure's label and title as a chip that takes the page straight back to it, with panel letters to follow a figure panel by panel; the step's animation plays under the message. A strip under the chat's title says step *n* of *m*, with **Back**, **Next** and a jump to any step. Type between steps and the tutor answers with the paper attached; answer a question step and the reply is the grade. The chat is saved among Chats and picks the walk back up when reopened. The separate Walk Through panel and the Explain pill are gone; the tutor can also point the Reader at a figure, panel or passage while it explains.
- **Source Classification can run on a decision model.** OpenRouter's TypeSafe Jev answers the one question the task asks — paper, article or book — with a probability per option instead of writing text. A **Decision models** submenu on the task's Advanced row offers it, `get_ai_task_settings` lists it as `decision_models` and `set_ai_task_settings` takes it for that task alone; it is a trial on that one task and appears in no other picker.

## 0.65.0 (build 119) — 2026-09-19

**Highlights:**
- **"Ask in side chat" is a small chat in a popover over the words.** Select words in a tutor's reply and the third action hangs a popover off them: the passage as its heading, a field that takes focus, the answer streaming under it. Nothing is written into the chat; an arrow button hands the exchange to a new chat when it grows into one.
- **The walkthrough column can be dragged wider.** Its leading edge is a grab handle: drag it left to widen a walk from 260 up to 900 points, never so far that the source keeps less than 320. Double-click puts it back at 340; the width is remembered across papers and scales with the UI zoom.
- **Chat on a Reader selection lands in a chat about that paper.** The Chat pill over a selection joins the open chat only when that chat is empty or its sources include the paper the words came from; otherwise the open chat is left as it is and the passage opens a new chat with that paper as its only staged source.
- **The sources chip on a Goal row opens the list of its sources.** The "11 sources" label is a button: a popover lists the Goal's pool, and a click opens that source in the Reader beside the Goals tab.
- **Merge Same-Day Sessions no longer fails when both calls had been read.** Two placed standup calls each carried an activity ledger, and the merge collided on a day only the duplicate had; the ledger now moves row by row, and a placed source no longer loses its engaged minutes on re-save.
- **A tool call the Mac finished while its relay socket was down still answers**, and a Mac that is merely slow is never reported as a plugin that lacks the tool: the relay holds the answer and delivers it on reconnect, and the gateway says the Mac did not answer instead of `Tool not found`.

## 0.64.0 (build 118) — 2026-09-19

**Highlights:**
- **Plan a Goal as its readings, a review and its work.** A Planner block now says what kind of hour it is: **Work**, **Read** or **Review**. Its one button follows: a Read opens the reading, a Review starts a review with the block's sources in context, Work opens a chat. Claude, ChatGPT and Grok plan toward a Goal over MCP with `add_time_block`, `update_time_block` and `revise_day_plan` (`purpose`, `goal_id`, `source_ids`; a review with no sources takes the Goal's), and the editor lets you change a block's kind. The Web Studio planner shows the word.
- **A walkthrough for a book chapter or an article, not only a paper.** **Walk through** appears on a chapter and on an article too: a chapter walk outlines its figures and passages in its PDF, an article walk steps through quoted passages the Reader scrolls to and flashes, and a book's row offers **Write Walkthroughs for All Chapters**. Claude and Codex can write and read them over MCP with the same four tools.
- **A walkthrough step lands on its panel, fast.** Back and Next answer in well under a second instead of a second and a half. A step about one panel boxes that panel alone and shows it enlarged in the panel, with letters to follow a figure panel by panel; every panel of a main figure is addressed in order; each figure step shows the figure's printed title; pressing the figure line or the quoted passage jumps the paper straight to it.
- **Walkthrough questions are answered in your own words.** A question step asks you to answer in the composer instead of picking from a list; the answer is graded against the paper with what was right, what was missed and the reference answer.
- **One standup, one session.** A Zoom call that dropped and was restarted files as one meeting: a second recording of the same series on the same day joins the first session's transcript under a "Reconnected at" line, and **Merge Same-Day Sessions** on a series' menu, and `merge_meeting_sessions` over MCP, fold sessions already split. A meeting's transcript is rows on its first frame, its series row wears the Zoom mark alone, and a Planner block holding only meetings is headed **Transcript**.
- **The Planner shows which readings have a walkthrough**, and `get_day_plan` lists each block's readings with their walkthrough status; blocks no longer print their hours; **the Now chip stands in the sidebar's footer**; the Memory row trails only the minutes still to go, with no flame or streak.

## 0.63.0 (build 117) — 2026-09-19

**Highlights:**
- **A paper can be walked through inside the Reader.** **Walk through**, beside Explain on a paper, writes a guided walk shown in a panel beside the PDF: each step scrolls to a figure, a panel or a quoted passage and outlines it, explains it in a few paragraphs, and some steps play a small drawn animation or ask a question graded in the panel. Select words in the PDF and press **Explain** on the selection bar to have them explained in place; **Ask about this step** hands a step to Chat. Assistants can write one over MCP with `save_walkthrough`.
- **The Planner's log carries its own answers.** A sitting the plan cannot account for is marked on its own card in the lane with a dashed edge and says why; its answers (**This is the work**, **Draw it a block**, **Count toward…**, **Extend to…**, **Leave it**) sit under a ⋯ at its corner. The side panel keeps Planned and Logged as two bars and says only how many sittings are not in the plan.
- **No two Planner blocks share a minute, and a block drags to another hour again.** A block drawn, moved or redrawn over another is refused by name; a dragged block stops flush against its neighbour or jumps past it, and every place the canvas puts a block finds the free time first. Over MCP, `add_time_block`, `update_time_block` and `revise_day_plan` refuse an overlap instead of leaving it standing.

## 0.62.0 (build 116) — 2026-09-19

**Highlights:**
- **The Planner has an X to close it.** Its top-right corner now shows the close control every other workspace surface has; closing the Planner when it is the only pane reveals Chat in place.
- **A Doc has a Share button.** Beside the More menu on an open Doc, **Share** opens a popover that is the one place to say who can open it: invite people by email (they read the page; a page reads the same for everyone but its author), an **Anyone with the link** row with Can read or No access, an **Anyone at \<team\>** row per team that shares a copy into the team and admits its members to the page, each reader with a remove control, and one sentence saying who can open the Doc, with **Copy link** beside it. Web Studio's publish dialog has the same rows and the same sentence, and `list_docs` reports it as `published_access_summary`.
- **The memory review is a committed session.** The Review mode sheet says what you are agreeing to before **Start Review**: the goal's minutes (fifteen by default), the window becomes the review, the clock counts while you are in it, and leaving early ends today's session. Leaving by any door — the ✕ by the clock, which asks first, another surface, another chat, or quitting — ends the day's session: the clock goes quiet, the chat can be read back but credits nothing, and there is no second start until tomorrow. Reaching the goal completes the day as before.
- **The Planner holds a Memory review block every day.** Today and every day ahead gets one **Memory review** block, the goal's minutes long, on the first free quarter hour. It is yours to move or delete, is never drawn twice or put back, and is marked done when the day's goal is met on any device; on today its **Chat** is **Start review**.
- **The Planner's side panel reads the log against the plan instead of listing it twice.** By day it shows **Today**, Planned and Logged as two bars, the Logged bar split by how the minutes stood to the plan (in its block, open time, off its block, outside any block), then **Not in the plan**: only the sittings the clock cannot explain, each with the off-the-block answers and, when a later block of the day named that source, **Count toward** that block. Once the day is shut down, or a past day is showing, the panel looks back: **How the day went** with the alignment sentence, **What you did** by thing, Notes, Reopen and Plan tomorrow. Web Studio draws the same two states.
- **A meeting whose transcript arrived is done.** A meeting block is the one block ForeverLM completes on its own: when the session's transcript is stored, however it arrived, the calendar block that meeting occupied is marked done in the same write that links the transcript to it. The clock still completes nothing, and a meeting that left no transcript waits for you to say it happened.
- **A Zoom meeting recorded on this Mac is found whether or not Save Captions was on.** The Zoom watcher reads the recording folders under ~/Documents/Zoom as well as the caption files: a converted recording becomes a session of its series, linked to the calendar block it occupied and transcribed by ForeverLM, a meeting that ran over into a second slot files as two sessions, and a recording Zoom left unconverted is handed back to Zoom to convert. Settings → Sources counts the recordings beside the transcripts.
- **Claude and Codex can see a paper's figures.** `inspect_paper_figure` returns a figure rendered from the paper's own PDF and cropped to it, with its caption and ForeverLM's explanation, or one panel alone; `show_source_image` shows any source's pictures by label, caption words, page or slide. The picture travels in the tool result as an image, so the assistant sees the plot rather than its caption.
- **The Now chip stands in the middle of the titlebar band.** Centred in every window's titlebar, clear of the sidebar toggle and the Sources controls, saying the block's title in full where it fits, with a hairline along its foot showing how far through the block the clock is; it steps aside while the Planner itself is on screen in that window.
- **A block's editor reads as the block, not as a form.** The title is a heading that wraps, the hour is two plain clock fields with the duration beside them, Toward and Project share one column, the block's sources sit in one Reading card, and the notes take the boxed field the Set a goal sheet uses.
- **A Goal set on one Mac survives another Mac's update.** The schema 120 step promotes to Projects only rows created before the day Goals shipped, so a Goal synced in from a newer build keeps its deadline.

## 0.61.0 (build 115) — 2026-09-19

**Highlights:**
- **Two Projects can be merged, and everything in the merged one follows.** **Merge into Project…** on a Project's ⋯ menu asks which Project it folds into and what the merged Project is called. Its sources (a source in both is kept once), chats, Goals, tasks, Docs, scheduled tasks, Schedule placements, Planner blocks, open questions, research questions, notes and workspace files move to the survivor, and the merged Project is deleted. Projects in different libraries do not merge. `merge_projects` over MCP does the same and answers what it moved; before this it left the chats pointing at a deleted Project.
- **A Goal can be for a Doc, a Site or an animation, and its row opens it.** A Goal row on the Goals tab carries the artifact it is for and opens it on click; without one, the click asks what the Goal is for. The row's menu gains **Link a Doc or Site…**, **Open**, **Change the Doc or Site…** and **Unlink**, and **Set a goal** offers the same link. Over MCP: `artifact_id` on `create_learning_goal` and `update_learning_goal`, and `artifact` on every Goal row.
- **A Goal can be deleted.** **Delete…** in a Goal row's menu, below Mark done and Archive, asks once and removes the Goal, its source pool and its Schedule tags; the sources stay in your library and a chat started from it stays in Chats. Over MCP: `delete_learning_goal`.
- **A source can be taken out of today's memory review.** Each chip above a review not yet graded carries a small × and **Remove from today's review** in its menu; the source leaves the day on every device and the tutor is told with your next message. Over MCP: `update_review_session_sources` on the day's `memory-YYYY-MM-DD` session.
- **A block's Zoom link is a button.** A web link in a block's notes, which is where a calendar import puts the meeting's conference link, is drawn above the notes as **Join Zoom**, **Join Google Meet**, **Join Teams**, **Join Webex** or **Open \<host\>**.
- **The Planner header keeps two buttons.** The timer that starts a bout, and one ⋯ menu with **Refresh from Calendar**, **New Column**, **Redraw the Rest of the Day** and **Plan the Day in Chat**; the done count stays in the side panel and the Today menu carries the same commands.
- **My Library lists your teams' artifacts beside your own.** The Docs, Sites, Animations and Artifacts homes list what your teams hold as well, each with a small two-person mark naming the team; opening one takes you into that team's library. The Artifacts home now loads its list itself.
- **The Set a goal sheet prompts instead of suggesting.** Its title field says *I want to understand…* rather than a whole example goal.

## 0.60.0 (build 114) — 2026-09-19

**Highlights:**
- **Goals are their own tab.** A Goals row sits in the rail between Planner and Artifacts and opens one list, nearest deadline first, each goal showing how long is left and how much time the last seven days gave it. **Set a goal** is one sentence and a deadline; a Project is optional, and the deadline is what makes a Goal a Goal.
- **A Planner block points at a Goal.** A block's editor gains a **Toward** picker, the card names the Goal, and the side panel's **Toward** rail shows the open Goals by nearest deadline with the time the week drew toward each — nothing is inferred from sources or Projects.
- **Cmd+F finds text on a page in the Browser.** The Browser pane has the readers' find bar: Cmd+F opens it, Return and the chevrons step through the matches, Escape closes it. Ctrl+F stays with the page.
- **Select words on one of your Sites and change them.** The selection bar on a site you published gains **Change**: a sheet with the selected words, Replace writes the new ones into the page and republishes it. The passage must appear exactly once on the page, or ForeverLM says so instead of guessing.
- **Linked in: where a source is used.** A source's context menu and the reader's ⋯ menu list the Docs grounded on it or citing it, the sites whose cards name it and the animations about it, each opening from the menu.
- **A Site published into a team Project stays in My Library.** The team gets a copy of the page at the same address; your own entry stays under your Sites, and a site that had gone missing this way comes back on its next publish.
- **A paywalled Elsevier paper is saved under its title, not "Redirecting".** The DOI's holding page carries no citation; the title now comes from Crossref, so the paper sorts and searches like any other.
- **Scheduling a source that is already on the Schedule for another goal now tags it to the new goal.** `assign_learning_journey_sources_to_day` with a `goal_id` no longer moves the day and forgets the goal.
- **A first robustness pass.** A failing database step is reported instead of silently shortening a list; a malformed numeric argument over MCP is refused instead of crashing the app; `save_animation` reads only files in the folders every other tool may read; a YouTube Short and its watch page are one source.

## 0.59.0 (build 113) — 2026-09-19

**Highlights:**
- **The block you are in, in every window.** A Now chip in every window's titlebar, and in a pop-out Reader's toolbar, says which block the clock is in and how long it has left: filled while the hour is on what the block named, hollow in open time, amber once ten minutes have gone elsewhere, a timer while a bout runs. Click it to open the block's sources and Project, start a bout, mark it done or skipped, give it fifteen more minutes, or answer the drift. Settings › Appearance › **Announce block changes** (off by default) also posts a notification when the clock crosses into a block that named its material.
- **A Site or page shared with a team is the page.** Sharing a ForeverLM site, an animation, a Claude artifact or a Codex site with a team, or filing one under a shared Project, left the team a Doc holding one line of the entry page. The team's copy now keeps the address, lists under the team's Sites or Animations and opens the page; sharing a rebuilt site updates the one entry; a ForeverLM site you published is opened to the team's roster.
- **Sources travel with what you share.** Share a Doc, site or animation with a team and the sources it carries or cites go into the team's library with it, files included, instead of being offered one sheet at a time.
- **Signing out lets a different Apple Account sign in.** The sign-in sheet no longer reuses Safari's Apple session, and the stored identity that provisions the MCP tunnel leaves with the session. The website's navigation gains a **Sign in** link.
- **A private Site opens from a browser again.** Signing in to a private Site or animation from Brave or Chrome ended on "There is no page here"; the access page kept a referrer policy that hid the origin from the Site host, the host refused a token minted a second ahead of its own clock, and a Site's own stylesheets and scripts were bounced to sign-in. All three are fixed and deployed.
- **The Artifacts gallery has no "All" chip.** The gallery opens on everything; the chips are the four kinds, and pressing the selected one again clears the filter.
- **Double-click an empty hour on the Planner to draw a block.** It draws an hour from the nearest quarter hour under the pointer and opens its editor; close that untouched and the block is gone again. A single click on empty time still draws nothing, so the click that puts an editor away never leaves a block behind.
- **Undo on the "Hid …" toast.** Hiding a paper, a book, a channel, a show, a chat, a meeting or a course now offers **Undo** in the banner that reports it; one Undo restores a whole batch.

## 0.58.0 (build 112) — 2026-09-18

**Highlights:**
- **Select an author in a reader and read everything they have written.** Selecting a name — a byline, an author in a reference list — adds a **Scholar** action to the bar over the selection, and it opens that author's Google Scholar results in the Browser pane, beside the paper when the reader is pinned. It appears only for selections that read as a name, and a drag that clips the last letter of a surname still finds the right author.
- **Planning tomorrow is the day's last block.** Every day the planner draws now ends with a short *Shut down · plan tomorrow* block, and the card that used to ask for a plan in the morning is gone. Days already past are left as they are.
- **A paywalled paper reads on the publisher's page.** A paper ForeverLM could not download opens as the publisher's own page in the reader, laid out as the publisher set it, instead of as stripped text — in the pop-out Reader window too. A publisher's *Download PDF* button no longer leaves an error over a page that loaded fine.
- **A re-imported paper takes back its place on the Schedule.** Deleting a paper and importing it again returns it to the day it was scheduled for.
- **Your teammates see your own name.** A roster row shows the account name ForeverLM greets you by, rather than the "You" placeholder CloudKit leaves behind for the signed-in account.
- **Assistants working the same Mac get in each other's way less.** Reads against the knowledge base now run together instead of queueing behind one another, and a call that takes a while is no longer reported to ChatGPT or Claude as a tool that does not exist while your Mac is still doing it. The connector's published surface is the app's own list of tools, all 136 of them.

## 0.57.0 (build 111) — 2026-09-18

**Highlights:**
- **Learning bouts put a clock on a stretch of learning, and the write-up earns the break.** Start a bout on a Planner block and the side panel gives it a timer. It ends when you say what you learned and what you still do not understand — and that write-up, never the clock, is what earns the rest that follows. A bout past its time keeps running and says how far over it is; nothing ends it but you. The break is a minute for every nine minutes learned, from five up to twenty, so a ninety-minute block earns about ten. Letting a bout go is always allowed, and earns nothing. ChatGPT and Claude can start, end and write up a bout too, because the reflection is usually a conversation rather than a form.
- **The Planner asks about the hour it is in.** When ten minutes of a block's hour have gone to things the block did not name, a card appears with three answers and no verdict: *This is the work* attaches what you are reading to the block, *Draw it a block* gives the real work its own time, and *Leave it* silences that one block for the day. A block that named no sources or Project is open time, and nothing in it can be off — so how strict the day is, is something you set when you plan it.
- **A morning without a plan is asked about once.** If the day has no block of your own, a notification in the window's top-right corner asks for one at launch. It waits there until you answer or close it, and closing it means not today. From two in the afternoon it asks about tomorrow instead, and the shutdown now offers **Plan tomorrow…** — so a day planned the night before never sees the morning ask at all. A morning of imported meetings does not count as a plan.
- **`/plan` now plans your day.** In a chat, `/plan` opens the day on the Planner (add `today` or `tomorrow`), and `/today` says what is on the clock right now. The Learning Journey keeps everything it had under `/journey`. The chat reads your day, calendar, Goals and recent work before asking anything, then draws the whole day in one go.
- **Your break has a timer on your iPhone.** The Home screen and the Today widget draw a live countdown for the running bout and its break, on the Lock Screen as well, and the phone notifies you when the break is over. Back to work can be pressed from the phone. The phone shows a break once the app is opened rather than the moment it starts.
- **An hour spent in ChatGPT or Claude lands on the clock where it happened.** A conversation imported into ForeverLM can carry the times it actually ran, and is drawn on the Planner's log at those hours instead of at the time you imported it.
- **The week counts what each Project really took.** Under the day's log, the side panel now shows, over the last seven days, the minutes each Project was given against the minutes its own material actually took. A Project the week gave nothing is still listed, and says "no time this week".
- **Animations: see how something in a source works.** Ask the chat to animate a mechanism from a paper, or `/animate`, and it draws one as code you can play, scrub and toggle. Claude and Codex can save one into your library through the plugin. Animations are hosted exactly as Sites are and stay linked to the sources they explain.
- **Docs, Sites, Videos and Animations fold under one Artifacts row.** The sidebar's top block is New chat, Planner, Artifacts, Browser. Artifacts opens a home with everything in it and filters by kind; the four rows fold underneath and keep whatever you had hidden.
- **Refuse a podcast show before a single episode is imported.** `Never Import <show>` sits beside Follow on a podcast's menu, and Remove All now blocks the show as well, so a music mix does not walk back in with the next episode played. Blocked shows are listed under Hidden Items with Import Again, and the list follows your account to your other Mac.
- **Zoom meetings are the transcript, never the recording.** The download-and-transcribe fallback is gone — it never once produced a usable transcript — so ForeverLM waits for Zoom's own. For meetings Zoom no longer transcribes, a helper transcribes a local recording on your Mac and files it the same way, using Zoom's own caption file when it left one. And the folder it watches is now a setting, shown in Sources settings with a count of the transcripts actually in it.
- **A cancelled meeting leaves the plan at once.** Delete a meeting in your calendar and come back, and the block goes without waiting out a cooldown. When a whole recurring series is cancelled, the side panel offers to clear the days ahead as well. A filed Zoom transcript now attaches itself to the block that meeting occupied.
- **A click on empty time in the Planner no longer draws a block.** Only a drag draws one, which is the gesture that says how long it is. Add Block (⇧⌘D) is still there when you want an hour without drawing it.
- **A long message you paste into a chat folds instead of freezing the window.** Anything over about two dozen lines shows its first six with a line count, a Show all toggle and a Copy button.
- **Papers no longer get stuck behind a cancelled cleanup.** An interrupted pass leaves the paper queued instead of retiring it with an error, and anything already parked that way heals itself with no Retry, no refetch and no second model bill.
- **Errors name the right service.** A request that never reached a provider now says ForeverLM could not be reached, instead of blaming a provider it never got to.
- **Your reviews show as a grid of days.** Clicking Memory used to list earlier reviews as a column of dates. It now draws half a year as a square a day — the colour deepens with the minutes you actually spent, a square with a review in it opens that day, and today's is outlined. No streak is counted out beside it: a week off is a gap in the picture, not a number to lose.
- **Claude and ChatGPT can run today's memory review.** The review that knows which concepts are due was only ever reachable inside the app; asking an assistant for it started an ordinary review instead. It is now a tool they can call, so "do today's memory review" works from Claude or Codex and the grades count.
- **Assistants see your whole library.** A tool call from ChatGPT or Claude now goes to your Mac whenever it is reachable, rather than to the cloud mirror, which lags it — on one day the mirror knew 3,002 sources against the Mac's 4,120.
- **Your own OpenRouter key talks to OpenRouter directly,** so a call it pays for no longer depends on ForeverLM's proxy being up, and the cost shown is the one OpenRouter billed rather than an estimate. Settings › Billing now also says truthfully what your key covers: with OpenRouter it pays for read-aloud voices and speech-to-text as well as text.
- **Notion links copied today work.** Notion moved to `notion.com`, and both link parsers now take it.

## 0.56.0 (build 110) — 2026-09-14

**Highlights:**
- **A site's links to your sources open in Reader, and read as ordinary links everywhere else.** Link a source in a published site by its own web address — its DOI, arXiv, publisher, YouTube or podcast page — and ForeverLM draws the library's card for it and opens Reader in the app. Outside ForeverLM, and for an address your library does not hold, it stays the plain link the page wrote, so a site written for the open web still reads right.
- **Find Linked Sources in a web article.** An article's ⋯ menu and its sidebar context menu read the article's links for the sources they point at — other articles, papers, videos, podcast episodes — and list them with the site, the kind and one line on what the article says about each. Add the ones you want one by one, or ask the chat to "find all the linked sources" and name the ones to add.
- **Choose whether models that train on your data are offered at all.** Settings › Data & Privacy now reads *Don't show models that train on my data*. Leave it off and every model is offered, with a row that trains saying so beside its price; switch it on and those models disappear from every picker. Meta's discounted Muse Spark Contributor tier is back in the catalogue either way, so the choice is yours rather than made for you.
- **A discounted model shows what it would have cost.** The list price is struck through beside the price you actually pay, so a discount is never mistaken for the full rate.
- **Hidden docs, sites and chats are the same on every Mac.** A doc, site or chat you hide on one Mac is hidden on every Mac signed into your account, and the ones each Mac had already hidden are brought together.
- **Your settings follow you between Macs more completely.** How a video sits beside its transcript, how much of the pane it takes, and which rows you have hidden or folded away in the sidebar now travel with your account like the rest of your preferences, instead of being set again on each Mac. Your existing choices are carried over as they are.
- **Reach the open page when the list is hidden.** With the Sites or Docs list collapsed, the pane header now names the page it is showing — click to rename it, drag it straight into a chat beside the pane, or right-click for the row's own actions.
- **Changing a published site touches only the files that change.** A chat asked to rework one page no longer reads back and re-sends the whole site. And when a plugin such as GitHub is not connected, the chat shows a card under the step that opens Settings → Plugins, instead of sending you to sign in through the Browser.
- **Docs link to each other and are easier to find in.** Type `[[` to link another doc from the keyboard, and a published page follows those links; a doc whose first heading is its title shows the name once; Cmd+F finds in a doc's rendered page too; a linked Google Doc that is slow or fails to load says so, with Reload.
- **Voice replies travel lighter.** A loaded source's text no longer rides in every realtime voice reply; the tutor reads passages on demand, so replies start sooner.
- **Connections say what they are doing.** The claude.ai connector lists ForeverLM's tools and keeps its session, and X's Connect button shows that it is connecting while macOS brings up the sign-in window.
- **Planner blocks drag cleanly.** A block just drawn no longer vanishes when dragged, and a moved block holds its new spot until it lands.

## 0.55.2 (build 109) — 2026-09-13

**Highlights:**
- **A table in a Doc is drawn as a table, and a wide one takes the pane.** A cell holding a link and a few words is a link again, not a source card squeezed into a narrow column, and a table of four or more columns spreads past the prose column to the pane's edge so its headings no longer break mid-word. Two- and three-column tables keep the prose column, and the **Page Width** picker in the Aa menu still sets the prose. The web library's editor draws the same.
- **A reopened Doc's source cards keep their picture and details.** Cards in a doc that was closed and reopened, or opened in a second window, showed a bare glyph and a title; they now ask the library again and show their thumbnail, metadata line and check.
- **Drop a source on an empty line in a Doc.** A paper, podcast, meeting, video or book dragged onto a blank line becomes a card in its place, where before nothing happened.
- **Voice shows the tutor at work while it prepares a quiz.** Instead of a still orb over "Listening", the orb thinks and the Mac transcript shows a spinner with the tool's label until the tutor's first words stream in.
- **A sidebar source row's drop outline clears when the drag ends.** The dashed outline no longer sticks to a row after a drop lands elsewhere or a drag is cancelled.

## 0.55.1 (build 108) — 2026-09-12

**Highlights:**
- **Source cards in a Doc are smaller.** A source dropped into a Doc is drawn at the size of the chat's Sources row rather than as a full paragraph: a smaller tile, a tighter line, and the metadata line straight under the title with no empty line beneath it. A card is now about two lines of prose tall where it was nearly four, and a bullet or number beside one is centred on its title again. The web library's editor draws the same card.

## 0.55.0 (build 107) — 2026-09-12

**Highlights:**
- **Drag a source from a chat into a Doc and it becomes a card.** A citation dragged from a reply's Sources list, like a row dragged from the Sources sidebar, now lands on a Doc as the source rather than as its address. Drop it on a paragraph and the paragraph stands on it, as before; drop it between paragraphs or below the last one and it is written as a card of its own, with the library's picture, its title, its author · venue · year line and a check that opens it in Reader. The same drag files the source into a Project, a Planner day or a chat's context, and the web library draws and takes the same cards.
- **Sources added to a running chat show in its transcript.** Dropping articles into an open chat before asking about "these articles" now leaves a folded line on your side of the transcript, "Added 3 articles to context", that opens to the sources by name; the tutor is told the same thing by title, so "these articles" resolves.
- **Clicking Docs in one window leaves the Doc open in another alone.** With two Studio windows, the rail's Docs and Sites rows and a doc opened from a chat or a Project act on the window they were used in; a doc open on your other display stays exactly where it was.
- **A reply's Web sources know a paper you already have.** The Sources list under a web-searched reply now recognises a saved paper by its DOI and by its Nature article id, so a paper saved from a recommendation link or its DOI reads as in your library instead of offering Add to Sources again.
- **The phone retries an iCloud blip once and says what did not start.** Every CloudKit read in the phone's model settings retries once after a dropped connection or a throttled request, and a route that still cannot be resolved names the activity, such as Listen, instead of a generic settings sentence.

## 0.54.0 (build 106) — 2026-09-12

**Highlights:**
- **Chat about, or highlight, a selection in every reader.** Podcast, meeting and YouTube transcripts now show the same **Chat** / **Highlight** bar over selected text that the article, PDF and EPUB readers do. **Chat** adds the passage to a chat (so does ⌘K); **Highlight** saves it with a text-quote anchor measured against the whole transcript, so its context reaches across speaker turns and a highlight saved over MCP from the stored text is painted by its words. Saved highlights are painted into the transcript, a click on one opens its card, the notes list's reveal scrolls to the turn and selects the words, and a plain click on a paragraph of a playing recording still seeks there. The pop-out Reader window's plain-text and PDF views gain the same Highlight, painting and reveal, and the highlight card gains a **Chat** action beside its colours, so a mark is always one press from a conversation about it.

## 0.53.0 (build 105) — 2026-09-12

**Highlights:**
- **Click a picture in a chat to see it full-window.** A figure the assistant showed, a page it screenshotted, an image it drew, or one you attached to your own message takes a zoom-in cursor; a click opens it on a dark backdrop over the whole window. It arrives fitted to the window; click the picture to zoom in around that point and again to fit it back, pinch or ⌘-scroll to magnify freely, and press Escape, ✕ or click beside the picture to close. ⌘C copies the picture, and its caption sits under it.
- **Select words in a reply for Add to chat, More details, or Ask in side chat.** Highlighting part of a reply shows a bar of three actions, and the reply's context menu offers the same three. **Add to chat** puts the passage into the composer as a quote. **More details** asks about it at once, as an aside while a tutor question is open and as an ordinary follow-up otherwise. **Ask in side chat** opens a new chat in the comparison pane with the passage waiting under its composer and this chat's sources attached.
- **The chat shows a figure from any paper in your library.** Ask about a figure in a paper a search just found, and the assistant shows it from the library's own PDF, cropped to the figure, without you attaching the paper first — and without going to the publisher's page. A reference that happened to start a line ("Fig. 2) offers…") is no longer mistaken for the figure's caption, and a label printed twice on one page no longer costs a paper its figure index.
- **Generate Explainer is in the reader's ⋯ menu.** When the reader is too narrow for the toolbar's lightbulb, the ⋯ menu offers **Generate Explainer**, **Rewrite Explainer**, **Open Explainer** and **Cancel Writing Explainer** for the paper or article you are reading — in the inline reader and in a pop-out reader window.
- **Append to an already imported chat over MCP.** `import_review_chat` with a `session_id` now adds the new turns to the imported chat instead of failing on CloudKit's encrypted record; the chat keeps its original dates.

## 0.52.0 (build 104) — 2026-09-12

**Highlights:**
- **A scheduled meeting series is on the Planner every day it meets, with its action items.** Give a meeting series a schedule (weekdays, start, length, time zone) from **Schedule…** on its sidebar menu or over MCP, and its occurrence is drawn on the Planner today and ahead before any recording exists, on the Mac and in the web library. Once a session's transcript is in the library, the new **Meeting Action Items** task reads it once and lists what it asked someone to do under the block, each with a tick that stays ticked everywhere.
- **Ask your assistant where the AI money goes, and let it fix the settings.** Three new connector tools read the AI usage ledger for any period, grouped by task, model and day with the route each task runs on and its catalogue price; read Settings › AI Models as data, catalogue prices included; and change the Default Model, a Background default or one task's override exactly as the pane's own controls do. The plugin's new `ai-cost-review` skill (1.0.5) turns them into a review: it names the tasks behind the spend, proposes cheaper catalogued models or a lower effort tier with the saving worked out from your own per-call token averages, shows the proposal as a table, and applies only the rows you approve. Unpriced calls stay counted rather than guessed, and a model with no known price says so.
- **A paper's cited papers live in the reader's ⋯ menu.** The quotation-mark button leaves the paper reader's toolbar. **Find Cited Papers** in the reader's menu reads the reference list and opens the cited-papers panel off the ⋯ button, where the read's progress and results show; once candidates exist the item reads **Cited Papers** with the number waiting to be added and opens the same panel, whose **Read references again** reads the list once more. The sidebar's context menu keeps **Find Cited Papers**.
- **Settings gains Data & Privacy.** One pane, under Account on the Mac and in the web library, says where your data is and who may keep it: your library lives in your own iCloud and ForeverLM holds no copy; a built-in model request leaves a billing line — provider, model, tokens, cost — and never the prompt or the answer; an MCP tool call is billed by name and count and its contents are not logged, with always-on MCP's hosted cache named as the one exception. It carries the *Don't let AI providers keep my data* switch, which moves there from AI Models › Chat, and a short guide to picking a model that does not train on your data: Anthropic, OpenAI and xAI under their API terms, Google's paid Gemini API, OpenRouter with the switch on, or your own router key. The iPhone's Settings section of the same name carries the same facts.
- **Settings › Connectors › GitHub and Google Drive say what they read.** The GitHub pane draws one card per organisation or personal account the ForeverLM App is installed on, with the repositories it may see there, and offers **Add an Organisation…** and **Disconnect…** from the pane; each Google account lists the meeting folders it reads, with a folder whose account was disconnected set apart.

## 0.51.0 (build 103) — 2026-09-12

**Highlights:**
- **The Planner draws several Google accounts at once.** Settings › Connectors › **Google Calendar** gains **Add Google Account**, each account its own Disconnect, and every account's calendars listed beneath it with a switch each; a calendar shared into two accounts is read once. The account already connected is kept.
- **Meetings that overlap sit side by side on the clock.** Blocks that share a stretch of time, two calendars' events at one hour or a block drawn over a meeting, are drawn in columns instead of one hiding the other, on the Mac and in the web library.
- **Zoom meeting sessions wait for Zoom's own transcript and pick it up on their own.** A recording whose transcript Zoom has not written yet reads "Waiting for Zoom's transcript" and is asked about again every quarter hour, with nothing to press; the recording itself is transcribed only if Zoom has published no transcript after three hours, or when you choose **Get Transcript**.

## 0.50.0 (build 102) — 2026-09-12

**Highlights:**
- **The Planner draws the Mac's own Calendar on the clock.** Settings › Connectors › **Calendar** turns on the Mac's Calendar app, so every account the Mac already holds — iCloud, Google, Exchange, subscriptions — appears on the clock without connecting anything separately and without Google's unverified-app screen. macOS asks for read access once, then each calendar gets a switch. Timed events become blocks that follow the event when it moves or is renamed; all-day, declined, free and birthday events stay off. The block menu opens the event in Calendar, and over MCP `get_day_plan` reports which calendar a block came from as `calendar_source`.
- **Speech on the iPhone plays at podcast loudness.** Realtime voice and read-aloud narration both run through a speech-gated make-up gain and a lookahead limiter before the speaker, so quiet narration lifts toward the level podcasts are delivered at instead of playing 3 to 10 dB under it, and nothing clips. The stored files, their iCloud copies and the Mac are untouched.
- **Listen on the iPhone starts a downloaded chapter in seconds.** A chapter whose audio already exists now plays from the first contiguous run of chunks instead of waiting for the last one, resuming past a saved position, with the rest arriving behind it. The banner, the playback bar and the mini player say what is happening — "Downloading narration · 12 of 40 chunks · 30% · 40s left", then "Playing · downloading the rest" — and the next chapter of a book is pulled down while the current one plays.
- **Realtime voice on the iPhone reconnects without saying so.** A replacement connection is handed the recent transcript before any microphone audio and is forbidden the "I'm back" sentence: it continues a reply the drop cut off, answers a question it never answered, and is otherwise silent until you speak. A socket that dies under a working audio graph now keeps the graph and the microphone, with the audio from the moment of the drop delivered in order, and an AirPods or CarPlay route change no longer counts as a reason to reconnect at all.
- **The ForeverLM connector in Claude Code stops falling back to an hourly sign-in.** The gateway now lets a rotated refresh token answer for as long as it would have been valid, following the chain of replacements to a live pair, so a session idle for a day rejoins without signing in again.

## 0.49.0 (build 101) — 2026-09-11

**Highlights:**
- **The Planner draws your Google Calendar on the clock.** Settings › Connectors › **Google Calendar** connects an account read-only and lists its calendars with a switch each. Every timed event becomes a block titled by the event, with the Meet link or location as its notes, and follows the event when it moves or is renamed; all-day events, declined invitations and the working-location markers stay off the clock. A calendar block is what the day is fixed around: **Extend** stops at it and the assistant's redraw keeps its time. Over MCP `get_day_plan` returns `calendar_event_id` and `calendar_link` on such a block (schema 109).
- **A paper the AI browser thinks is paywalled offers Mark as Paywalled on its row.** When the browser walks away from an abstract-only publisher page without the explicit purchase text it needs to mark the paper itself, the row under "Papers that need attention" now shows **Mark as Paywalled** beside "PDF needed", with what the browser saw in its tooltip; one click files the paper under "Marked paywalled". Attaching a PDF or text, clearing the paywall status or converting the page to an article retires the suspicion (schema 110).
- **Re-importing a playlist as a course revives the videos an earlier removal dismissed.** A playlist imported and removed before left a tombstone on each video, so importing it again created an empty course and said every video was already in the library. Importing a playlist is asking for exactly those videos: the tombstones are cleared, archived rows are revived, a failure on one video is counted and named, and a course that ends up with nothing attached is discarded rather than left as an empty shell.
- **Hide a Site or a Doc.** A site or doc's ⋯ menu gains **Hide Site** / **Hide Doc** beside Archive. Where Archive is the record's state and travels to every device and team member, Hide is this Mac's own view: the record, its page and its team copies are untouched and nothing syncs. Each home's filters gain **Hidden**, which lists what was hidden with a Hidden badge and offers **Show** from the same menu; the chat's `/doc` and `/site` pickers skip hidden records. Over MCP, `update_doc` takes `is_hidden` and every Doc payload reports `is_hidden` and `hidden_at` (schema 111).

## 0.48.0 (build 100) — 2026-09-11

**Highlights:**
- **Planner blocks are no longer sorted into deep work, shallow work, meetings and breaks.** A block is a stretch of the clock given to one thing, and its title says which. The segmented picker leaves the block editor and the browser's dialog, every block draws in one tint, and the day's measure is the minutes done of the minutes planned. **Extend** pushes every later planned block along, and the assistant's redraw reads what is fixed with other people from a block's title. Over MCP `kind` leaves `add_time_block`, `update_time_block`, `revise_day_plan` and `get_day_plan`, whose `deep_work_minutes_planned` and `deep_work_minutes_done` become `minutes_planned` and `minutes_done`.
- **A Planner block holds several sources, and starts a chat with them in context.** Drop sources on a block to add them; drop several on an empty hour and one block carries them all. The card shows a chip per source it has room for, the editor lists them, and **Chat** on a card, in its menu, in the editor and in the browser's dialog opens a fresh chat with the block's sources as its context and an unsent line naming the block. Schema 108 adds `time_blocks.source_ids`; the three block tools take `source_ids` (the old `source_id` is still read) and `get_day_plan` returns `source_ids` and `source_links`.
- **A block drawn and then closed untouched is gone again.** A press on the clock or **Add Block** opens the editor over a new block; closing it without an edit drops the block, and any edit keeps it.
- **The Planner's log reads under the names things carry now.** A paper saved from a download and named later, a chat retitled, a Doc renamed: each span shows the current name in the pane, the side panel and `get_day_plan`; a thing since deleted keeps the name it was seen under.
- **The Planner's clock holds the whole day.** Midnight to midnight, scrolled to the working hours when it opens, so an evening block can be drawn without the grid running out.
- **Google Drive connects more than one Google account.** Settings › Sources › Google Drive adds an account or folder beside each connected account and disconnects one account at a time; every folder and file remembers which account it belongs to.
- **A course's row spins while its lectures are imported**, where its item count will be, from the moment the import knows which course it is for until it finishes.
- **A quoted passage sits above the composer.** Quoting a passage from a reply no longer pastes `> ` lines into the field; it is drawn as a quote above the words, with its own ×, and goes out ahead of the message as the blockquote the bubble draws.
- **Meeting icons and Web Studio pictures can be drawn with GPT Image 2.5 Flare and Sunburst**, priced from OpenAI's published table; GPT Image 1 Mini stays the default.
- **A YouTube video whose captions cannot be fetched shows the failure**, with **Retry Transcript** in the reader and **Get Transcript** in its right-click menu, instead of sitting under Processing.
- **A site or doc dragged onto a chat joins it**, also when its own pane is open beside that chat.

## 0.47.0 (build 99) — 2026-09-11

**Highlights:**
- **A chat too long for one tool call imports whole.** `import_review_chat` gains `session_id`: import the first chunk plainly, then pass the id that call returned with each further chunk and its turns are appended after the stored ones. The session keeps its title, `source_ids` on a chunk join the session's and are marked reviewed, a summary, score or model given on a chunk replaces the stored value, a retried chunk identical to the stored tail is acknowledged and not stored twice, and an unknown id is refused rather than starting a new session. The hosted service appends the same way and needs no `source_ids` for a chunk.
- **The plugin (1.0.4) gains a chat-export skill.** A conversation held with another assistant comes into ForeverLM as a chat, never as a Source; the Markdown it produced becomes Docs linked as `foreverlm://doc/<id>`, the works it cites are linked as `foreverlm://source/<id>` after each is confirmed, a long chat continues with `session_id`, and the stored transcript and every link are verified before the export is called complete. The Gemini CLI extension (1.0.3) carries the same skill.
- **A web article blocked by a publisher's security check finishes from the reader.** When the hidden fetch is answered by a bot check and the reader shows the article anyway, the reader's page becomes the source's content. Earlier builds archived the check's own page as the source's document, which kept the reader's page from ever replacing it; that archive is no longer kept, a source parked as blocked drops it, and a row still carrying one from an earlier build heals the next time the reader shows the article. The hidden fetch also waits up to thirty seconds once a check has started clearing.

## 0.46.0 (build 98) — 2026-09-11

**Highlights:**
- **Notion is a connector.** Connect it at app.foreverlm.com/notion-connect, tick the pages and databases the connection may read, and a chat or an assistant searches and reads them through five new MCP tools (`search_notion`, `get_notion_page`, `list_notion_databases`, `get_notion_database`, `query_notion_database`). Read-only by construction; nothing read is stored.
- **The Planner's log reads by thing.** The day's lane draws one card per sitting, tinted by the kind of work that took most of it, with the minutes actually logged banded inside, glances folded into a count, and a **What you did** list beneath, on the Mac and on the web.
- **The Planner opens on today.** An app left running overnight no longer shows yesterday; the pane selects today on every appearance and moves on at midnight unless you put it on another day.
- **Slack is managed in Settings.** Its Connectors row says **Connected** with the rest of the list instead of seconds later, and the Slack pane is now the connector's home: connect a workspace in a sheet, flip its channels, or disconnect it, without leaving the app.
- **The Videos row hides like the rest of the sidebar's top rows.** Right-click **Videos** and choose **Hide Videos**; **Show in Sidebar** on the Projects header brings any hidden row back. Build 97 shipped the row without that item.
- **Hide any source from its right-click menu.** A podcast episode, paper, article or video hides with **Hide**, above **Remove…**, and a multi-selection hides as one with a single toast. Hiding is now purely visual: the row leaves the list and the source stays in chat, search, reviews and the MCP tools.
- **A hidden show or channel stays quiet for the AI.** Hiding a whole podcast show or YouTube channel keeps its episodes out of chat, search, reviews and the tools, except an episode you bring back from Hidden Items, which returns to both the list and the AI.
- **Hide a whole book from the Books tab.** Select a book and press Delete, or right-click it: the confirmation names the book and offers **Hide Book** and **Remove Book**, instead of acting on the chapter it would resume.
- **Settings › Sources from an assistant.** The MCP contract adds `get_source_settings` and `set_source_settings`, which read and flip each source family's **Search & AI** and **Tab** switches exactly as the pane does.
- **The Background model works again with Ramp Router off.** Paper ingestion and every task following the Background model reported *AI is not configured* after 0.45.0 held Ramp off; a stored Ramp pick is served by OpenRouter, and every stored Ramp Router selection moves back to OpenRouter by itself.
- **No Explainer row in the sidebar.** The indented row under a paper or article is gone; the explainer opens from the Reader's Explain button and from **Open Explainer** and **Rewrite Explainer** in the source's right-click menu.
- **Share with Team lists only your teams.** **New Team…** is gone from the submenu; teams are created from the library switcher or Settings › Account › Team.
- **EPUB chapters keep their names.** A book whose table of contents only lists page spreads (*Pages 12–13*) now takes its chapters from the book's real contents page instead of arriving as dozens of chapters named after page numbers.

## 0.45.0 (build 97) — 2026-09-10

**Highlights:**
- **Import a real EPUB through MCP.** The public catalog gains `import_epub`: an assistant hands over the original file (15 MB at most) and the book arrives as a book, chapters and pictures intact, instead of flattened text through `add_source`.
- **A chat no longer dies when a lab is momentarily refusing a model.** A Gemini 3.8 Flash chat used to end in a red "Provider returned error (429)". The managed proxy now lets a standard-speed request move to the same model's other endpoint when one refuses, and drops a sampling knob (temperature, say) that one of a model's endpoints does not take, so that second endpoint stays reachable. When a lab does refuse, the error names the lab and its reason. A Fast or Flex pick still runs only on the tier it names.
- **Ramp Router is off for now.** Ramp deactivated the shared key, so every text request goes through OpenRouter until the route is switched back on; a Ramp policy on an account is kept but not acted on.
- **A chat can show a video's slides.** Ask for the slide that shows a point and the chat runs the reader's slide capture as a tool, then shows the slide it found.
- **The model picker prices a model at the speed it is set to, Flex is back, and the newest model leads each group.** Prices follow the chosen speed's endpoint, the Flex tier is listed again beside Standard and Fast, and each maker's most recent release sorts first in Settings and the picker, from OpenRouter's own release dates.
- **A trackpad pinch zooms one chat panel.** The chat under the pointer changes size; a chat window on another display keeps its own.
- **Copy Name on Sites and Docs, and a GitHub mark on repository-backed Sites.** A Site or Doc row's right-click menu copies its name, and a Site built from a repository shows the GitHub mark on its row.
- **The Feeds pane says what its Project toggles do.**

## 0.44.0 (build 96) — 2026-09-10

**Highlights:**
- **A chat can use the Browser.** Ask a chat to open a page, and it works in a tab of its own in the Browser pane — under any profile you have signed in with — clicking, typing, pressing keys and turning pages with real input, so it reaches what a plain fetch cannot: a Kindle book at read.amazon.com, a paywalled journal, a Google Doc, a page drawn by scripts. While it works, the activity row shows a small live picture of the tab; click it to open the tab in the Browser. **Take a screenshot** shows you the page as rendered in the answer and, on a model that reads images, lets the chat see it too — so "take screenshots of every page of this book" turns the pages and shows each one. Signing in stays yours: the chat asks you to sign in in the Browser pane and never types a password or payment detail.
- **The Browser says when a page wants a passkey, and offers the page in your browser.** Passkeys in the Browser pane wait on an Apple entitlement ForeverLM has requested; until it arrives, a sign-in page that asks for one shows a notice under the toolbar with **Open in Brave** (or your default browser), where the passkey works. The notice disappears by itself in the first build that carries the entitlement.
- **`/site-prompt` writes the prompt that builds a Site elsewhere.** Type `/site-prompt` in a chat, with an optional focus, and the tutor replies with a prompt in one code block, ready to paste into Claude, Codex or any assistant that has the ForeverLM connector: it opens with *Use the ForeverLM connector to make a ForeverLM site that explains …*, spells out what the chat worked out, lists the sources as `foreverlm://source/<id>` links so `publish_site` draws them as source cards, and names the Project the Site should be filed under.
- **After a side question, the next message is a follow-up.** The Side question token used to leave the composer with the message it marked, so the next thing typed went to the quiz as an answer — and a message sent while the side question's reply was still being written could never be a side question at all. The token now stays until you answer or skip the tutor's question, or take it off, and a follow-up typed mid-reply queues as a side question and joins the lane.
- **A queued message's × sits beside it.** The × that hands a queued message back to the composer was drawn at the far left of a wide transcript, nowhere near the message; it now sits against the bubble.
- **Web citations to pages you already keep are library citations.** When a web-searched reply cites a page that is already a source in your library, the inline citation now opens your copy — drawn as the numbered citation and source card any library source gets — instead of linking out to the web. The Web sources list under the reply still shows the page as Added.
- **An explainer sits under its source.** The "Explainer: …" rows are gone from Articles. A paper or article that has an explainer shows it as an indented **Explainer** row directly beneath, with its length and listening time, in the Mac sidebar and in Web Studio; it opens, plays, drags and removes like any source, and leaves with the source it explains. The source's right-click menu offers **Open Explainer** and **Rewrite Explainer**. On the iPhone the lists leave explainers out and the source's lightbulb reaches them as before.
- **Sites holds only sites.** A Doc you publish on foreverlm.com stays in Docs, with its Published badge and address, instead of moving to Sites and back on every Publish and Unpublish. Sites now lists the sites published from ForeverLM and the Codex sites and Claude artifacts you link, nothing else; its **ForeverLM** filter is those sites alone. The Docs home's **Published** filter is back beside All, Drafts and Archived.
- **Open a Site in another window from the Site itself.** The ⋯ menu in an open Site now offers **Open in Other Window**, whether the Site is linked from Claude or Codex or published by ForeverLM. It uses the same window picker as every other pane, opens a second Studio window when there is none, and keeps that specific Site open there. Open Docs gain the same header action for consistency.
- **Explainer videos.** A new **Videos** row in the navigation rail, beneath Sites, holds short films ForeverLM makes about a concept: say what to explain in your own words, optionally pick a paper or article to ground it, choose a length (three, five or eight eight-second scenes), and the writing model storyboards it while Google's Veo 3.1 films each scene with its own sound and a narrator's voice. The film plays in the Videos pane and wherever the source opens, with the storyboard underneath and a link back to the source; its narration is the source's text, so it searches and reads on the phone like any other source. The exact price is quoted before anything runs and asked every time — scenes times eight seconds times Google's published rate at the resolution you chose in **Settings → AI Models → Videos** — and a scene Google could not finish is not charged. **Generate Explainer Video…** in a paper's menu starts one about the paper, and `/video` followed by a concept opens the composer from the chat.
- **Muse Spark 1.2 Contributor is gone from the picker.** Every chat on it failed with OpenRouter's "Paid model training violation (account settings)": Contributor is Meta's cheaper tier whose discount is paid in letting Meta train on what you send, and ForeverLM's routing account never sends prompts to hosts that train on them. Your Muse Spark 1.2 selection is untouched; a saved Contributor selection asks you to choose another model rather than quietly billing the full-price tier. The refusal itself now reads as a sentence about what the model does with your data, whether or not **Don't let AI providers keep my data** is on, since that switch could not have helped.
- **A Site can be public.** `publish_site` takes `visibility: public`, and the Site opens for anyone with its address: no sign-in, cached at the edge, visible to search engines. New Sites stay private, an update that leaves visibility out keeps the current choice, and switching either way signs every open browser session out of that Site. A paywalled source PDF still attaches only to a private Site.
- **Select text on a Site and take it to a chat.** Selecting a passage in an open Site raises **Add to Chat** and **Copy**. Add to Chat opens a new chat beside the Site carrying the passage, its page and heading, and the Site itself, so the tutor can fix the Site's files and republish to the same address. Copy puts a prompt for Claude or Codex on the clipboard.
- **Rename a Doc or Site.** **Rename…** sits at the top of a Doc's or Site's ⋯ menu, on the Mac and in Web Studio. It renames the library entry; the linked page keeps its own title.
- **Sending a pane's source to another window closes the pane.** Open in Other Window from the Reader used to leave a "Continue reading" pane behind; when the Reader was the pane's visible tab, the pane now folds into its neighbour or gives way to Chat.
- **Connector sign-in returns straight to your app.** Signing the ForeverLM connector in from Claude Code or another local client no longer stops at a "Signed in to ForeverLM" page; the browser hands the sign-in back to the app directly.
- **`include_source_files` belongs to `publish_site`.** `publish_doc` no longer lists the parameter, which it never read; `publish_site`, which has always used it, now declares it.

## 0.43.1 (build 95) — 2026-09-10

**Highlights:**
- **Explainers on iPhone.** A bulb beside every paper and article says where its explainer stands, and a tap does what comes next: dim when there is none yet (tap writes one and starts its audio), filled once the script exists (tap generates the audio and plays it as it arrives), accent-coloured once the audio is ready (tap listens). The reader has the same control beside Listen, with Open Explainer and Rewrite Explainer on a hold, and Cancel while the writer works. An explainer written on the phone is the one the Mac's Explain button opens, and one written on the Mac plays on the phone whether or not the Mac ever generated its audio.
- **Explainers read as essays.** An explainer opens in a measured serif column under a masthead: what it is, the title of the paper or article it explains, how many words and about how many minutes it takes to hear, and a link back to the source. Notes, highlights and find work exactly as before.
- **Follow up on a side question, or take it to a new chat.** The card under a side question now has two rows. **Follow up** asks more in the same lane while the quiz keeps waiting; **New chat** lifts the side question and its replies into a chat of their own, in the same Project with the same sources, where the tutor holds nothing back. **Back to the question** is still there underneath. Follow-ups join the lane instead of starting a new one, so a whole detour folds to one heading, and the heading folds it at any time.
- **A pane's scroll bar can be dragged again at the edge of the center area.** Take hold of the scroll bar's knob in a chat, Doc or Site pane that borders the sidebar or the Sources pane and it scrolls, where before nothing happened: an invisible strip down each edge of the center area, there to turn a dragged tab into a new pane, was taking the click before the scroll bar saw it. Dropping a tab or a source at the edge works as before.

## 0.43.0 (build 94) — 2026-09-10

**Highlights:**
- **Cancel an explainer while it is being written.** Explain used to put up a passing "Writing an explainer of …" notice and nothing more, so a write nobody wanted any more ran to the end and was saved. The notice is now a banner that stays while the writer works and carries **Cancel**; the Reader's Explain slot shows the same small × beside its spinner that Listen shows while audio generates, and the source's right-click menu offers **Cancel Writing Explainer** in place of the greyed "Writing Explainer…". Stopping saves nothing — a source that already had an explainer keeps it — and a reply the model sends after the cancel is dropped rather than saved.
- **Flex, and a price on every speed.** On the OpenRouter route the composer's Speed submenu gains **Flex**, OpenAI's lower-priority tier at about half the Standard price, listed cheapest first beside Standard and Fast; a Flex pick names OpenAI's flex endpoint on the wire the way Fast names the fast one, and the chip shows a tortoise while it is on. Every speed now quotes its price and promotion from the endpoint list the app actually routes by: in build 93 Fast could open without a price and Standard fall back to the list price, because the submenu decided its rows from one copy of that list and priced them from another. A speed pick also survives a failed fetch of that list instead of quietly dropping to Standard.
- **The model menu's price is the one OpenRouter charges.** GPT-5.6 Sol read "$5 in / $30 out · 50% off" while OpenRouter was charging $2 in / $10 out with the discount already inside: the live price lookup keyed the alias `gpt-5.6` instead of the `gpt-5.6-sol` row the request is routed to, and Anthropic's dashed versions missed their dotted rows the same way. Both lookups now build the same slug.
- **A memory review can grade the conversation it opened with.** When today's review took a recent chat as material, the tutor asked about it and then stopped: "the grader rejected the source as outside today's review list", because the review's record listed only its papers and articles, and a chat is not one. The record now carries the whole material list, chats included, on the Mac and on the phone, and a review prepared before this build reads the chat back off its own briefing when it is opened.
- **Only the OpenRouter models on sale.** Settings → AI Models → Browse OpenRouter models gains a **Discounted** chip beside the search field. On, the list is every tool-capable model OpenRouter is currently running a promotion on, biggest cut first with the "N% off" badge each row already carried, and search narrows within it; it is the same set as the discount filter on openrouter.ai's model page.
- **A Site's source card opens in the other window again.** Right-click a source card on a Site and Open in Reader, Open in New Window and Open in Window 2 now do what they say; in build 93 the menu closed and nothing happened, because the item's action arrived after the menu had already let go of it. The Reader's own Open Link, Open Link in Browser and Download Linked File on a right-clicked link were dead the same way, and work again.
- **Archive a Site or a Doc.** A site or doc's ⋯ menu gains **Archive Site** / **Archive Doc**: the record keeps its body, its page and its Project links and only leaves the list. Each home's filters gain **Archived**, which lists what was put away, shows it with an Archived badge and offers **Restore** from the same menu; the chat's `/doc` and `/site` pickers skip archived records. Over MCP, `update_doc` takes `is_archived` and every Doc payload reports `is_archived` and `archived_at`. The archive date travels with the record across devices (schema 106).
- **Drop a source on the Planner.** Drag a paper, chapter or any source row onto the Planner's clock and a deep block for the reading is drawn where you let go, ninety minutes long and titled with the source; drop it on a block instead and that block becomes the reading's. The block shows the source as a chip that opens it in the Reader beside the Planner, its menu gains **Open Source** and **Remove Source**, and the editor shows the source with an open and a remove control. Over MCP, `add_time_block`, `update_time_block` and `revise_day_plan` take `source_id`, and `get_day_plan` returns it with a `source_link`. Schema 107 adds `time_blocks.source_id`.
- **The Planner logs your day.** Beside the blocks, a lane draws what ForeverLM saw you actually do: a paper open in the Reader (reading, or listening and watching for a podcast or video), a chat you were having, a Doc you were writing — each span titled and timed, and each a link that opens the paper, the chat or the Doc. The Deep work section adds a line of what was logged, kind by kind. The log is recorded a minute at a time from the reader's existing engagement heartbeat, chat turns and Doc saves; a pause longer than ten minutes starts a new span, so lunch shows as a gap. It rides in the day's record to your other Mac and reads back over `get_day_plan` as `log`, and it never marks a block done: the plan and the day sit side by side, and the judgement stays yours. Schema 107 adds `day_activities`.
- **The Docs and Sites list toggle moved to the left.** The button that hides and shows a pane's list of docs or sites now sits at the pane's leading edge, ahead of its title, where the window's other collapse controls are, instead of among the actions at the top right.

## 0.42.1 (build 93) — 2026-09-10

**Highlights:**
- **Open a Site's source in another window.** Right-click a source card on a Site and choose Open in New Window, or Open in Window 2 when a second window is already open, and the paper opens in that window's Reader while the Site stays where it is, full screen on one display with the reading on the other. Open in Reader keeps opening it beside the Site, and the card's menu no longer offers to download a link that is not a file.

## 0.42.0 (build 92) — 2026-09-10

**Highlights:**
- **Copy a chat's link.** A chat's sidebar menu gains **Copy Link**, which puts `foreverlm://chat/<id>` on the clipboard. Opening the link resumes the chat in the app; pasting it to Claude or Codex working through the ForeverLM plugin lets them read the chat over MCP — `get_review_session_transcript` and every other tool that takes a `session_id` accept the link as given, and a chat still in progress returns its turns so far.
- **The Papers tab no longer has an Import from Zotero or Paperpile button.** Moving a reference-manager library into ForeverLM is done with an assistant: the ForeverLM plugin's paper-library-migration skill imports each paper through the normal pipeline. The Papers tab keeps **Upload PDFs…** and the drop target.
- **Use the native app.** Web Studio is temporarily unavailable. `app.foreverlm.com` now links to the Mac download, while connector authorization for Slack, Linear, GitHub, and hosted MCP remains available for the native app.
- **A Site shows your sources as the library's own cards.** A page that links a library source (`foreverlm://source/<id>`) gets the same banner the Sources sidebar draws — the source's own thumbnail, its title, author · venue · year — on the web as well as in the app. At publish the Mac renders the thumbnails and stores them with the site's files, so a chat no longer has to draw its own; a card opens the source's public page in a browser and Reader beside the site in the app. Ask for the papers themselves and each linked paper's stored PDF travels with the site, so the web card opens the paper and keeps the publisher link; a paywalled PDF only joins a private Site.
- **Pick a speed, and see what it costs.** On the OpenRouter route the composer's model menu gains **Speed: Standard / Fast** for models whose lab publishes a fast-processing endpoint on OpenRouter (GPT-5.6 Sol, GPT-6 Astra, Claude Opus and Fable, among others). Each speed is listed with its own input / output price from that endpoint, a Fast request targets the endpoint explicitly with fallbacks off, and a bolt on the model chip shows Fast is on. The menu also names OpenRouter's current promotion beside a price ("· 50% off") instead of leaving the discount unexplained.
- **Mention a connector with `@`, like in Claude.** Type `@` in the chat composer and the popup offers your connected connectors — `@slack`, `@linear`, `@github` — with their marks; `@slack what did #general discuss` sends your words as typed and the model reads Slack live for the answer, and a bare `@slack` asks about recent activity. The `/slack`, `/linear` and `/github` commands and the small connector marks under the composer are gone; the mention can sit anywhere in the message, and a name that is not connected is ordinary text.
- **Published Sites are private.** Opening a ForeverLM Site now requires the owner's Apple sign-in. A Site filed in a team Project also opens for accepted team members, and removing a member invalidates their Site session when the roster refreshes.

## 0.41.0 (build 91) — 2026-09-09

**Highlights:**
- **Follow feeds, not just journals.** Settings → Journals is now **Settings → Feeds**: paste the home page of a Substack, a Medium publication, a WordPress or Ghost blog, an arXiv listing, a subreddit or a journal, and ForeverLM finds its feed — trying the conventional paths (`/feed`, `/rss`, `/feed.xml`, `/atom.xml`, `/index.xml`) when a page advertises none. New posts are judged for your Projects on the same terms as papers, each with its source named; housekeeping posts are never suggested. Suggestions appear as **New from your feeds** in a Project's sources.
- **Ask a connector from the chat composer.** Type `/slack`, `/linear` or `/github` followed by your question and the model reads that service live in this turn; a bare command asks a sensible default (recent Slack activity, your open Linear issues, the Project's repository). Small marks under the composer show which connectors are connected and start the command with a click. Study chats offer `/slack` only, since they carry only the Slack tools.
- **Connectors say what they read.** Settings → Connectors names each connection's scope once connected — the X account whose bookmarks are imported, the YouTube source and followed channels, the Google Drive folders, the Slack workspaces and how many channels in each, the Linear workspace and user, the GitHub login and organisations. Web Studio's Connectors panel says the same.
- **Search one field only.** Start the sources search with `title:`, `author:`, `journal:`, `year:`, `doi:` or `site:` to confine it to that field; a bare query still searches everything, including the indexed text.
- **Zotero or Paperpile: a one-time import instead of a connector.** The Zotero or Paperpile connector is gone. Choose **Import from Zotero or Paperpile…** at the top of the Papers tab to copy a Zotero data folder, a BibTeX or RIS export with its PDFs, or a folder of PDFs into your library once; your reference manager is read, never changed. The docs explain why a paper has to live in your iCloud library before ForeverLM can search it, read it aloud or review you on it, and the ForeverLM plugin (1.0.3) gains a skill that walks an assistant through the same migration.
- **A removed meeting stays removed.** A meeting session or series you remove is no longer brought back by a Zoom notice forwarded to the recordings mailbox, a connector re-pushing its history, or a folder refresh; only re-adding it yourself in the app brings it back.
- **Codex sites are Sites.** A `….chatgpt.site` page — and any Claude artifact, ForeverLM site or Google Doc — pasted, dropped, shared from the phone or sent over MCP is linked in Sites (or Docs) instead of being scraped into an article, which for a Codex site would have been its sign-in page.
- **Planner polish.** The block editor opens under the block at the point you clicked and stays inside the clock, sizing itself to its controls so labels are never cut; the Running behind card says when a long-past block ended ("ended 11:30 · 9h ago") instead of counting hours over, and the side panel's spacing, chips and notes field are tidied.
- **Highlights open beside the mark.** Clicking a highlight opens its card as a popover on the mark itself, with the comment field ready, instead of at the top of the reader.

## 0.40.0 (build 90) — 2026-09-09

**Highlights:**
- **Plan your day in time blocks.** A new Planner tab draws your day on a clock: press or drag on empty time to block it for deep work, shallow work, a meeting or a break, move and resize by hand, and mark blocks done as you go. When the day slips, **Redraw the day** asks your model to redraw the rest of it as a new column, keeping meetings fixed and deep work first; the earlier columns stay readable. Close the day with **Shutdown complete**. A chat, Claude or ChatGPT can read and draw the plan too, and Web Studio shows the same day. Its commands live in a new **Today** menu in the menu bar: Open Planner (⌘D), Add Block (⇧⌘D), New Column, Redraw the Rest of the Day, Plan the Day in Chat, Start Today's Review, and Shut Down the Day.
- **Explain a paper, out loud.** Beside **Listen** on a paper or article, **Explain** writes a spoken explainer — why the work matters, what the authors set out to find, how, what they found and what it changes, about seven minutes long — saves it as its own source next to the original, opens it, and narrates it with your read-aloud voice, cost alert and all. The sidebar's **Generate Explainer** does the same, and rewrites an explainer you already have. The explainer is an ordinary source: it syncs to your iPhone with its audio, and it goes when the paper goes. Claude or ChatGPT can ask for one with `generate_explainer`.
- **A chat can publish a real website.** Ask a chat for a site and it publishes HTML, scripts included, at `sites.foreverlm.com/<your-slug>/` — a one-page site or a whole folder, inline or straight from a GitHub repository you have connected. Each site runs in its own sandboxed origin, apart from your account, and appears in your Sites section beside your published Docs.
- **Side questions live on the reply.** The pinned question row and the Answer / Side question switch are gone. While the tutor's question is open, its footer gains a side-question icon: one click puts a *Side question* token in the composer, the aside is answered without giving the open question's answer away, and the next Return answers again. ⌥Return still works.
- **Listening no longer goes quiet after the opening.** The second audio unit is requested together with the opening and units ramp up in size, so playback continues without the gap after the first chunk; if a unit is still on its way the bar says so instead of "Playing".
- **The phone names the narrating model, and follows the Mac's pick.** Generating audio on iPhone shows which model is speaking, and the read-aloud model and voice you choose on the Mac are the phone's too. The first-sync welcome now fills an iPad.

## 0.39.0 (build 89) — 2026-09-09

**Highlights:**
- **Ask a side question in the middle of a quiz.** While the tutor's question is open, the composer pins it beside an **Answer / Side question** switch (⌥Return always sends a side question). The aside is answered, not graded, a **Back to the question** card brings the quiz back, and once you have moved on the aside folds to a heading you can reopen.
- **Keep your prompts off hosts that keep them.** A new switch, *Don't let AI providers keep my data* (Settings → AI Models → Chat on the Mac; Settings on iPhone), routes every OpenRouter request only to hosts that neither retain prompts nor train on them. A model with no such host says so, and you can pick another or turn the switch off. It follows your account.
- **Click a citation to see the passage.** Clicking a `[1]` in a chat opens the source and flashes the passage the claim came from for a few seconds, without saving a highlight.
- **Long books scroll and jump.** The reader's scroll bar can be grabbed on a 1,500-page book, the toolbar counts pages instead of chapters for a PDF book, and **Go to Page…** (⌥⌘G) jumps to a page by number.
- **Retrieved sources read as cards.** A source the tutor pulled into context shows as a card with a readable passage instead of the model's raw text.
- **Pictures come from pages that have one.** When the tutor shows a figure from a paper or book, only a page with a figure caption or a real picture on it qualifies, so a title page no longer stands in for a diagram.
- **Table-of-contents "chapters" are refused.** A book whose split produced a hundred one-page chapters named after contents lines is refused at import with the reason, instead of being written to your library.
- **Quoting an equation keeps the line whole.** Quoting a passage with an inline equation no longer splits it across lines; the equation comes back as the TeX the reply used.
- **Zoom cloud recordings arrive by mail.** Forward Zoom's "Meeting assets are ready" notice to `recordings@foreverlm.com` (a Gmail filter can do it for you) and the recording lands in the right meeting series on your Mac.

## 0.38.0 (build 88) — 2026-09-09

**Highlights:**
- **A reopened chat keeps its sources.** The paper you dropped into a chat stays in the model's context when you reopen the chat, whether you moved it into a Project since or left it for a week; before, it came back as a title the model had to ask for. Moving a chat between Projects while it is open now updates the Project chip and its files in place.
- **Book chapters stop citing the table of contents.** A chapter whose title had run on into the next chapters' headings is now cited under its own heading.

## 0.37.0 (build 87) — 2026-09-09

**Highlights:**
- **Ask a teammate for a paper a team Doc cites.** When a Doc shared with your team cites a paywalled paper that only its author holds, the card now offers **Request**; the author sees **Share** on the same card and a banner above the Docs home listing what only they can answer, and one click copies the source into the team, file included. Sharing a Doc into a team offers to carry the cited sources the team lacks up front, so most requests never need to exist. Over MCP: `request_share`, `list_share_requests`, `fulfil_share_request`, `decline_share_request`, and `include_cited_sources` on `share_with_team`.
- **Link a Project to its GitHub repository.** GitHub is the third connector after Slack and Linear: authorize once at app.foreverlm.com/github-connect, install the ForeverLM app on each organisation you want read, and a chat, Claude or ChatGPT reads repositories, files, code search, issues, pull requests and commits as you, read-only. A Project carries its `owner/repo` from the inspector's **Repository** section, and a chat in that Project knows which repository to look at. **Settings → Connectors → GitHub** shows the connection.
- **Slack reads every workspace you connect.** A second Slack workspace no longer hides the first: channel lists say which workspace each channel is in, search runs across all of them, and app.foreverlm.com/slack-connect gains **Connect another workspace…** and **Disconnect this workspace**.
- **Team Doc cards answer to the team library.** A source card in a team Doc checks the team's copies, not your private library, so every member sees the same cards, and **Add to Sources** on a team Doc files the paper into the team.
- **PDF highlights are just the mark.** A highlight in the PDF reader no longer sprouts a speech-bubble glyph at the end of every line or over the words; the yellow mark alone is the note, and clicking it opens it.
- **Signing in is sturdier.** The Mac app's Sign in with Apple hand-off no longer fails when the browser drops a cookie during two-factor prompts, a blocked Apple pop-up says why instead of "[object Object]", and Web Studio opens a brand-new Apple Account's library instead of "Studio unavailable", walking you through iCloud when it refuses.

## 0.36.1 (build 86) — 2026-09-08

**Highlights:**
- **Doc links open where you are.** A `foreverlm://doc/…` link from Codex, a chat or the Terminal now opens in the Studio window you already have and brings ForeverLM forward, instead of adding a window behind the app you were in. Those background windows could not show Publish, Update Page or Move to Trash; that is fixed with them.

## 0.36.0 (build 85) — 2026-09-08

**Highlights:**
- **Linear, read-only.** Connect a Linear workspace at app.foreverlm.com/linear-connect and ask a chat, Claude or ChatGPT about an issue, a team or a project: ForeverLM reads Linear as you, with the single `read` permission, and never creates, edits, comments on or assigns anything. Six tools: one issue with its comments, a text search, a filtered list (team, state, assigned to me, recently updated, project), the teams, the projects, and one project with its issues and recent updates. **Settings → Connectors → Linear** shows the connection and opens the page; **Disconnect Linear** there revokes the grant.
- **Make a linked site your own.** A Codex site or Claude artifact in Sites can become a ForeverLM page in one step, from its ⋯ menu or with `adopt_page` over MCP: the page is published on foreverlm.com and from then on you, the chat, Claude and Codex edit it here. The original site is not touched. Linked pages also keep a Markdown copy now, with their headings, lists, tables and links, instead of a flat text dump.
- **Brave's reading list, read properly.** Articles saved in Brave reach the Articles tab with their title, the date you saved them and whether you have read them, exactly as Safari's do; an article you removed from Brave stays removed. If an old version of ForeverLM once asked you which browsers to import from, that answer is retired and Brave is on again; `defaults write com.foreverlm readingListBrave -bool NO` still turns it off.
- **`/site` in the chat, beside `/doc`.** Type `/site` and a few letters to add one of your Sites to the chat's context, the way `/doc` adds a Doc; `/doc` now lists only Docs and `/site` only Sites.
- **Use another account switches instead of starting over.** A linked page's sign-in notice now lists the browser profiles you already signed into, so a second Google account comes straight back; **New Profile…** keeps the fresh-jar route.
- **ForeverLM can be your web browser.** Choose it under Default web browser and links open in the Browser pane; this is also the ground for passkeys in the Browser, which wait on Apple's entitlement.
- **Sites open at once.** A Site draws on the Mac with the same renderer foreverlm.com uses, so the page is there the moment you open it instead of after a round trip to the server.

## 0.35.0 (build 84) — 2026-09-08

**Highlights:**
- **A browser inside ForeverLM.** The rail's new Browser row opens web pages in tabs, with an address bar (⌘L), back, forward and reload. Popups open as tabs beside their opener, downloads land in Downloads, and **Add to Sources** saves the page you are reading, as the browser rendered it when the publisher will not hand ForeverLM the text.
- **Profiles keep sign-ins apart.** Every tab belongs to a profile with its own cookies. Library is the one the readers and paper downloads share; any other profile is the browser's alone, so ChatGPT can run on one Google account while the Google Drive connector keeps another.
- **A linked site can use another account.** A Codex site, Claude artifact or Google Doc in Docs and Sites opens under a **Sign-in Profile** from its ⋯ menu. When it asks you to sign in, **Use another account** gives it a fresh profile and opens the Browser pane on the same address so you sign in yourself; the page picks that sign-in up.
- **Customize source types in one place.** The source tab bar's ⋯ menu ends in **Customize Source Types…**, a popover that pins, unpins and reorders every type; a tab's context menu offers the same beside Unpin.

## 0.34.0 (build 83) — 2026-09-08

**Highlights:**
- **A published page is a Site.** A doc lives in Docs while you write it and moves to Sites the moment it has a page on foreverlm.com, next to the Codex sites and Claude artifacts you link; it still opens as its page with **Edit** and **Update Page**, and it comes back to Docs when you unpublish it. Sites filters by where a page lives: **All**, **ForeverLM**, **Claude**, **Codex**.
- **Edit Docs and Sites from Codex or Claude.** `write_doc` and `edit_doc` take `publish: true`, which updates a published page in the same call at the same address with the same readers. For a linked Claude artifact or Codex site the tools now say the route: edit it where it lives, then `link_page` again with the same address and the new text to refresh ForeverLM's copy, or `unlink_page` to make it an editable doc.
- **Linked sites wear their marks.** A Claude artifact carries the Claude mark and a Codex site OpenAI's, beside the Google Docs mark, on cards, rows and the page header.

## 0.33.0 (build 82) — 2026-09-08

**Highlights:**
- **Sites, beside Docs.** The navigation rail has a new **Sites** row: the Codex sites and Claude artifacts you link into ForeverLM, as cards with **All**, **Claude** and **Codex** filters, a search and **Link a Site…**. Paste a `….chatgpt.site` address or a `claude.ai/code/artifact/…` link and the page opens in ForeverLM as itself, with a read-only text copy that chat and review can read. Docs is for what you write here and for linked Google Docs, and its button reads **Link a Google Doc…** again. Everything you had already linked lands in the right section on its own.
- **`link_page` and `unlink_page` over MCP.** An assistant can put a Google Doc, a Claude artifact or a Codex site into ForeverLM from its link, and pass the page's text along so the copy is there at once; `list_docs` and `read_doc` report `claude_artifact` and `codex_site` kinds. `link_google_doc` and `unlink_google_doc` keep working as the same calls.
- **Updating installs the latest release.** When a newer release appears while an update is already downloaded or staged, the app now discards the older one and offers the newest, instead of installing the old build and immediately asking again.
- **The development build has its own MCP tunnel**, so a Dev build and the installed app no longer take the connector from each other; a Mac that stops answering loses the tunnel within about thirty seconds instead of holding it.

## 0.32.0 (build 81) — 2026-09-08

**Highlights:**
- **Select what you want changed on the page.** Nothing is outlined ahead of time. Select words, a sentence, a paragraph or a run of them, and a bubble over the selection offers **✦ Edit with AI** and **Edit text**. The AI changes only the words you selected; Edit text opens the passage's Markdown with your selection marked.

## 0.31.0 (build 80) — 2026-09-08

**Highlights:**
- **Change a block's words yourself on the page.** The field under a hovered block now has **Edit text** beside **Ask**: the block's Markdown opens in a field, links kept as written, and **Save** (⌘↩) writes it, with **Undo** for a moment. Ask still hands the change to the AI.
- **A launch no longer announces a refused iCloud record it is about to retry.** The "iCloud refused a record and parked it" toast at launch was reporting a record the same launch then saved; it now speaks only for what a launch cannot retry on its own.

## 0.30.0 (build 79) — 2026-09-08

**Highlights:**
- **Edit a Doc on the page you read.** Hover any paragraph, heading, list item, table or profile facet in the Page view and press **✦ Edit** at its corner: describe the change, and the page redraws with the proposal in place under **Keep**, **Try again** and **Discard**. Nothing is written until Keep, which offers **Undo** for a moment; a published page still changes only on **Update Page**. Web Studio's Page view offers the same.

## 0.29.0 (build 78) — 2026-09-08

**Highlights:**
- **The Docs home is a gallery.** The rail's Docs row lands on a home page: **All / Published / Drafts** filters, search, a prominent **New Doc**, and every doc as a card, newest first, with its title, where it is filed or its published address, Draft / Published / team badges and the last edit. Web Studio's Docs destination opens the same home.
- **Edit a published page yourself, or with the AI.** The chrome line reads **Edit** while a page shows and **Update Page** while a published doc is being edited. **Edit with AI** on the selection bubble, or **AI** on the chrome line, proposes a rewrite of the selected passage or the section at the caret, with **Replace**, **Insert below**, **Try again** and **Discard**; nothing is written until you choose, and ⌘Z undoes it.
- **Share a published page with specific people by email.** The Publish sheet's password option is now **Share with specific people only**, with a field for their addresses. A reader types their address on the page's gate and follows the link that arrives by mail from share@foreverlm.com; taking an address off the list shuts that reader out on their next visit.
- **Team Docs: drafts that publish, and two writers never lose an edit.** In a team library a Doc opens read-only; **Edit** takes a private draft, **Publish** merges it back over the team copy and asks before replacing a passage both sides changed, and **Discard Draft…** throws it away. Two members editing one Doc at once are merged line by line.
- **The account menu is shaped like Claude's.** The identity header names the open library, one **Library** row drills into the switcher, and while a team is open an entry named after the team opens its own settings, which now also appear as a **Team** group in Settings. A comped account's usage row reads *Paid for by ForeverLM*.
- **Memory asks before the review takes the window.** Clicking the Memory row, the daily reminder or Today's review puts up the Review mode sheet first; only **Start Review** opens the review, and **Not now** leaves everything in place.
- **A large memory review syncs again.** A review no longer grows to cover a bulk import, and a session too large for one iCloud record travels as an asset instead of failing with "record too large". A chat now vouches only for the sources it cites, so one broad Project question no longer puts the whole Project into the next morning's review.
- **Reader and rail.** A PDF book scrolls and searches as one document; chat lists on the rail show ten rows and then a **Show more** footer; a numbered list in a chat reply keeps its numbers past 9.
- **MCP:** `publish_doc` takes `readers` and refuses `password`; `list_docs` reports `published_restricted` and `published_readers`. Web Studio's chat gains `list_docs`, `read_doc`, `write_doc` and `edit_doc`.

## 0.28.0 (build 77) — 2026-09-07

**Highlights:**
- **A short description on every Project card.** Under a Project's title there is room for one or two lines about it: add it from the Project page's **Description** section, from the New Project sheet, or on the phone. It is display copy for you, separate from the Instructions that guide chats inside the Project.
- **Unpin a Project from the sidebar without archiving it.** **Unpin from Sidebar**, on a Project folder's right-click menu, its gallery card's menu and its overflow menu, takes the folder off the rail and nothing else: the Project stays on the Projects page, in selectors and in Today. **Pin to Sidebar** brings it back into place.
- **Docs: the doc's controls sit on the pane's chrome line.** The published address, Page or Edit, the formatting menu and the overflow moved up beside New Doc, and Page view starts right under them; opening a published doc no longer flashes "cancelled" before the page appears.
- **Chat zooms to one panel of a figure.** Asked for Figure 1A, the chat now shows that panel enlarged rather than the whole composite, and a whole-figure answer lists the panels it can enlarge.
- **MCP:** `create_project` and `update_project` take `summary`; `get_project` reports it.

## 0.27.0 (build 76) — 2026-09-07

**Highlights:**
- **Add a paper's cited papers to your library.** A paper open in the reader has a quotation-mark button in its toolbar: **Find cited papers** reads the reference list off the PDF, looks each entry up in Crossref and OpenAlex, and lists what it found with **Add to Library** and **Dismiss**. Papers you already hold are marked rather than offered again, decisions sync between Macs, and the reader's menu and the sidebar's context menu offer **Find Cited Papers** too.
- **Closing the find bar clears its match.** A word found in an article no longer stays boxed in gray after the bar closes; text you selected yourself is left alone.
- **Reference cards recognise a Nature paper hosted elsewhere.** A Doc's card for a Nature-family PDF served from another site now matches the paper already in the library instead of offering to add it again.

## 0.26.0 (build 75) — 2026-09-07

**Highlights:**
- **Journals: follow the journals you read.** Settings → Journals takes a journal's home page or RSS link; every twelve hours ForeverLM checks the feed and offers new articles that fit a watched Project as "New in journals" in that Project's source pool, with Add and Dismiss. Read the details at /journals.
- **Voice starts while AirPods connect.** Starting realtime voice in the seconds after AirPods take over the Mac's audio no longer fails with an audio-device error; the app waits for the devices to settle and retries, and says what happened if they keep changing.
- **The library switcher lives in the account menu.** The rail's top is New chat and Notepad again; My Library, each team and the team commands sit in the bottom-left account menu, whose badge names the open team.
- **A refused team says why.** When iCloud declines to create a team, the Team pane shows the reason under the field instead of a silent nothing.
- **Papers show the real ingestion phase.** An uploaded PDF's row no longer reads "Attaching PDF…" for the whole pipeline; it names the phase the paper is actually in.

## 0.25.0 (build 74) — 2026-09-07

**Highlights:**
- **Teams: a library several people share.** Create a team in Settings → Account → Team, invite people through Apple's sharing sheet, and switch between My Library and each team at the top of the navigation rail. Share with Team copies sources, Projects, Docs and chat transcripts into the team; every Project gains a task board with statuses, assignees and due dates. Read the details at /teams.
- **Podcast episodes from private feeds get the real transcript.** Episodes an older build had filed under their web page held only show notes; they now resolve to the public episode and receive Apple's transcript, and show notes are never treated as an episode's content.
- **The word Feynman is gone; the feature is a review.** Review sessions, the tutor and the chat tools all say review now, in the app, in storage and in the MCP tools (`import_review_chat`).
- **A chat can edit a Doc in place.** Asked to integrate or fix something in a Doc, the chat now changes that Doc with `edit_doc` instead of writing a new one, and tells you when a published page needs republishing.
- **Published pages offer Add to library only for real sources.** Company sites, press releases and bare links stay as links; a profile's sources fold away under a disclosure.
- **A memory review's question can be taken to a chat.** Discuss in new chat opens a chat beside the review with the exchange as context, without grading another attempt; the review's × takes the click in a docked window.
- **MCP: seven Teams tools.** `list_teams`, `create_team`, `share_with_team` and the four task tools, desktop-only.

## 0.24.0 (build 73) — 2026-09-07

**Highlights:**
- **Dictation comes back faster.** After you stopped speaking, the transcript waited on billing bookkeeping that had nothing to do with the words: the server held the text until it had polled for an exact cost, and the Mac wrote its own ledger before showing it. Both now happen after the transcript is on screen, and the connection is opened while you are still talking. Every request also records how long it took, so slowness can be read from the ledger instead of guessed at.
- **Papers from a publisher you are signed in to download through the reader.** nature.com hands its PDFs only to a browser, so a paper your subscription covers showed its full text in the reader while the download behind it failed and the paper sat as "Metadata incomplete". When ForeverLM's own download comes back with a page instead of the file and you have opened that publisher in the reader, the app now fetches the PDF through the reader's own session, opening the paper's page and clicking its Download PDF control the way you would. Recheck all on paywalled papers uses the same route.
- **The reader shows a loading bar.** Publisher pages often show nothing for seconds while a bot check or a sign-in page loads, so a working click looked dead and got clicked again. A thin bar along the top of the page now appears the moment a load starts and fills as the page arrives.
- **Chat looks in the paper's PDF before the web.** When you asked about a figure the paper's index did not list, such as a supplementary figure, the chat gave up and searched the web for a picture that was on page 2 of the PDF it already had. The reply now points the model at the paper's own pages first.
- **The context gauge reads the right window.** The GPT-5.6 line was pinned at 256k when it accepts 922k of input, so chats read as nearly full and sources were trimmed that would have fit; Claude Opus 4 and Together's Inkling were pinned too high. The pinned table was audited against the labs' pages and corrected.

## 0.23.2 (build 72) — 2026-09-07

**Highlights:**
- **eLife papers download again.** eLife's pages stopped advertising a PDF link, so an open-access eLife paper sat in Papers that need attention until a bot check stopped the search. ForeverLM now asks eLife's public API for the file, which names the PDF directly, before trying anything else.

## 0.23.1 (build 71) — 2026-09-06

**Highlights:**
- **Papers from publishers you have signed in to download again.** ForeverLM's own downloads carried your reader sign-in as a fixed set of cookies and ignored the ones a publisher sets on the way, so nature.com's sign-in bounce looped until the download gave up with "too many HTTP redirects", and every Nature paper sat in Waiting to find PDF. Downloads now follow that bounce the way the reader does, so a paper your subscription covers comes down as its PDF, and Recheck all on marked paywalled papers can recover it.
- **A paper's supplementary file is never saved as the paper.** Download PDF on a publisher page could pick the first PDF link it found, which on Nature is the Reporting Summary, and file those four pages as the paper. Supplementary information, source data, reporting summaries and peer-review files are now skipped everywhere a PDF is picked or attached, and the reader says so when that is all the page offers.

## 0.23.0 (build 70) — 2026-09-06

**Highlights:**
- **Quote a passage from a reply into your next question.** Select words in a chat reply and a **Quote** pill appears over them, the same bar the Reader shows for a selection; the reply's right-click menu offers **Quote in Chat** too. Either drops the passage into the composer as a quote with the cursor on the line beneath it, so the follow-up is typed under the words it is about. A draft you had started keeps its words and the quote follows them, and the sent message shows the passage as a quote above your question.
- **A paper becomes a paper from its web page only when you ask.** Builds 68 and 69 took the page the reader showed for a paper without a PDF as the paper's text the moment it loaded, and a signed-in reader watched its paper go into cleanup showing a raw page dump. That no longer happens, and the background fetch never reads a publisher's page as the paper either: a paper without a PDF waits in Papers that need attention. For a paper you can read on the publisher's site, the reader's toolbar and menu now offer **Save Paper from Page**: it stores the page's text as the paper, asks the publisher for the PDF once more with your signed-in session, and when the file is still refused prints the page you are reading to a PDF and saves that as the paper's file, so the paper has the PDF everything else expects. The access wall, or a page that is only the abstract, is refused with a message saying so.
- **A publisher's preview is never mistaken for a paper.** Two Nature Neuroscience papers read as finished on the abstract, the figure titles and the Extended Data legends, which run to thousands of words while the paper itself is absent. The full-text check now counts only the body, text already stored that fails it is dropped so the paper asks for its PDF again, and the reader shows the publisher's page in its place. A Nature News & Views piece filed as an article also stays one instead of being promoted back to a paper on every discovery pass.

## 0.22.6 (build 69) — 2026-09-06

**Highlights:**
- **A paper opens on the text ForeverLM has for it.** A paper whose PDF the publisher will not serve now shows its saved text, and only falls back to the publisher's page when there is no text to show. Papers whose full text arrived without a PDF were the ones affected: the reader offered the PDF ahead of the text it already held, and never loaded that text in the first place, so a finished paper could sit behind a lock screen. Signing in to a publisher in the reader also survives the round trip now, so the page that comes back from a login is saved as the paper.

## 0.22.5 (build 68) — 2026-09-06

**Highlights:**
- **Podcast catalogs sort in episode order.** An episode you never played now takes its publish date, so a whole show imported at once lists newest first instead of in the order it was imported. Played episodes still sort by your last listen.
- **A paper you can read stops asking for a PDF the publisher will not give.** Opening one used to end at a lock screen saying the PDF is paywalled, even for a paper you have access to, because ForeverLM's own downloads knew nothing about the publisher you had signed in to in the reader. Sign-ins done in the reader now count for everything the app fetches, the **Download PDF** button in the reader's toolbar included, so a paper you have access to can end up with its real PDF attached. And when the publisher still refuses the file, the reader opens the publisher's own page, where you can sign in, instead of the lock screen.
- **A paper you can read online is a paper ForeverLM can hold, PDF or not.** Publishers such as Nature let a subscriber read a paper on the site without ever offering the PDF, and the paper sat in Papers Needing Attention with nothing to show for it. Open it in the reader, signed in to the publisher there if need be, and once the page in front of you is the paper its text is stored as the paper's content and goes through the usual cleanup and metadata extraction, so search, chat, review and Listen work on it. The background fetch reads the publisher's page the same way when every PDF route fails. A page that is only the abstract and a purchase panel is never taken for the paper, and the row keeps asking for the PDF until one turns up.

## 0.22.4 (build 67) — 2026-09-06

**Highlights:**
- **Follow a podcast show whole.** Right-click any episode and choose Follow: every episode Apple Podcasts holds for the show is imported now, and each new one arrives on its own from then on, played or not. Unfollow keeps what you already have.

## 0.22.3 (build 66) — 2026-09-06

**Highlights:**
- **Follow YouTube channels.** Under Settings → Connectors → YouTube, paste a channel's address or @handle and its newest 50 videos land in a group of their own in the YouTube tab, with every new upload imported automatically from then on. Stop Following keeps what you already have.

## 0.22.2 (build 65) — 2026-09-06

**Highlights:**
- **An article the reader can show is an article ForeverLM saves.** A publisher security check that blocks the background fetch used to leave a row red while the very page sat open in the reader. The reader now hands its loaded page over: the text is stored, the HTML archived for offline reading, and the block lifted, once the page in front of you is the article and not the check. The background fetch also waits out a check that clears on its own instead of taking the interstitial for the page.
- **Hidden shows have a way back.** Every sources list ends with a quiet row saying what is hidden in that tab; click it for Hidden Items, where a show unhides in one click and expands to its hidden episodes. While you search, the row says how many hidden items match, and opening the page carries the search along. Unhiding a show brings back the episodes another device hid alongside it, and **Import All Episodes** in an episode's context menu adds a show's whole catalog from Apple Podcasts, played or not.

## 0.22.1 (build 64) — 2026-09-06

**Highlights:**
- **Opening a long chat from history loads without jumping.** A row above the visible part of the transcript that shrank while you were at the bottom used to push the newest message off the screen, and rows could flash at thousands of points tall for a frame before their real height landed. Both are fixed: the newest message stays at the bottom, and every row opens at its real size.

## 0.22.0 (build 63) — 2026-09-06

**Highlights:**
- **The memory review picks yesterday's sources by how you engaged with them.** Where you stopped is no longer enough: a paper paged to its end in seconds, or a post that fits on one screen, needs time behind the position before it counts as read, and a source you chatted about is consumed whatever the reader saw, is dated to that conversation, and opens the review with what you took away from it. Highlights lift a source a level. What you opened but never got into is named in the briefing as also opened, not reviewed, and never quizzed. The review and the Memory row now open with the day's ledger — sources, time, how many were discussed in chats — so you can check the picker against your own memory of the day. Time is measured while a reader is frontmost and while audio or video plays, on the Mac and the phone.
- **The thumbs under a chat reply teach the tutor.** A like or dislike on a tutor turn is now kept with the exchange, synced to every device and Web Studio, and a dislike asks in one field what was wrong. A background pass, Question Calibration, distils what you rewarded and rejected into a short calibration the review and study prompts read, so the tutor matches the grain of the questions you liked and stops asking the kind you did not.
- **The Review mode sheet says less and can be told to stop.** Two lines instead of three paragraphs, and a Don't show this again checkbox that sticks whichever button closes it.

## 0.21.0 (build 62) — 2026-09-06

**Highlights:**
- **A published Doc opens as its page.** A Doc published on foreverlm.com now opens as the rendered report, with its live address in the header; **Edit** reveals the Markdown source, and the page replaces the editor rather than sitting beside it. The Docs list marks the row **Published** and shows its foreverlm.com/share/ address. Web Studio does the same.
- **See and copy a page's password.** The Publish sheet shows the current share password, with Show and Copy Password, and still replaces or removes it. A page protected before this build keeps its password but cannot show it until you set a new one.
- **Assistants see what is published.** `list_docs` reports each Doc's published state, address and password, and `publish_doc` returns the password it set, so a research agent can hand back a link and the word that opens it.

## 0.20.0 (build 61) — 2026-09-06

**Highlights:**
- **Drop pictures into a chat.** A screenshot from Finder, an image dragged out of a browser, or one pasted with ⌘V waits as a thumbnail above the composer and goes to the model with your next message — or on its own, when the question is "what is this?". The transcript keeps the picture above your words, with Copy and drag-out like a figure from a source. A model that reads text only is refused before anything is sent, with Retry offered once a vision model is picked. Pictures are attached to the message, not imported as sources, and live on the Mac that attached them; another device shows "not on this device" in their place.
- **Find anything in Slack with one search.** A chat asked about something posted in Slack now searches every enabled channel as far back as the workspace keeps, reads the thread a hit belongs to in full, and sweeps channels one by one only when search is unavailable. A channel read pages back through any window up to ten years and says when it stopped short instead of calling one page the whole window. A workspace connected before this build is asked once to **Grant search access** at app.foreverlm.com/slack-connect.
- **A reply with sources no longer jumps as you scroll.** The Sources footer under a cited reply was built only once its cards had been looked up, so the row measured short, grew by a line per source when the cards landed, and did it again every time it scrolled back into view. The row now reserves that space from its first paint, so the transcript stays where you left it.
- **Your own address for a published page reaches the Mac app.** The Publish sheet's address field described under 0.19.0 missed build 60 by minutes; this build carries it, together with the move of published pages to foreverlm.com/share/. Links to the old /d/ addresses forward.
- **A Slack connection follows your account.** When Apple re-issues your Sign in with Apple identity, the Slack installation, the relay address, connector authorizations and the hosted iCloud link now move to the new identity on its first request, instead of Slack showing Not connected and a fresh relay address.

## 0.19.0 (build 60) — 2026-09-06

**Highlights:**
- **A published page can have your own address.** A page on foreverlm.com no longer has to live at twelve random characters: the Publish sheet, Web Studio's Publish dialog and `publish_doc`'s `slug` take an address of your choosing — `foreverlm.com/share/techbio` — when the page is first published or at any update. Pages now live under `/share/`; the `/d/` links already sent forward there. Changing the address of a page already shared moves it, and the old link forwards to the new one for as long as the page is up, so nobody who has the first link loses the page. An address another page already holds is refused.
- **Published pages read like reports.** A research report on foreverlm.com now opens with a filterable directory of the companies it profiles, draws each profile as a block of labelled facets with numbered citation chips, breaks tables out of the text column, and keeps a contents rail beside the prose on a wide screen. Pages are rendered when they are read, so every published page picked this up without an update.
- **Add to library on every published source.** Each source card on a published page carries Add to library, which opens Web Studio with the address filled in, or opens the source when your library already has it. A signed-out reader is told what the sign-in is for and lands in the same dialog afterwards.
- **View a Doc as its page inside the app.** The Docs pane header's View as Page shows the doc exactly as foreverlm.com renders it, published or not, and its Add to library controls file sources straight into this Mac's library.
- **Deep Research opens each company's own channels.** The research agent now reads a company's News, Blog, Research and Publications pages and the Substack or newsletter they link to before relying on search results, treats a technical blog as primary evidence, and names the channels it checked.
- **Searching the Books tab no longer freezes the app.** Typing into the Books search stalled the Mac for as long as the word took to type against a large library; the chapter filter now reads the index the library already keeps, and the search looks inside chapters.
- **Listen on the phone adopts audio the Mac already made.** A chapter the Mac narrated hours earlier no longer says "Preparing audio…" and starts a second generation; the phone waits for the manifest iCloud has announced and plays it, and the resume point follows the account.
- **Deleted course material no longer comes back as a citation.** The exact-word search now skips hidden sources and the same excluded set every other library tool uses, so lectures from a removed course stay out of a chat's answers.

## 0.18.0 (build 59) — 2026-09-05

**Highlights:**
- **A published page can require a password.** A research report shared with a few people should not be open to anyone who is forwarded the link. Require a password in the Publish sheet sets one; readers enter it once on a small form at the page's address and are remembered for thirty days. The site keeps only a salted hash, never the password, so the password is yours to pass on separately from the link; changing it signs every reader out, and updating the page without touching the password keeps it. In the Doc's header the globe becomes a lock. Web Studio asks the same question in its Publish dialog, and `publish_doc` takes a `password`.

## 0.17.0 (build 58) — 2026-09-05

**Highlights:**
- **A Doc publishes as a page on foreverlm.com.** A research report is written to be read by people who do not have ForeverLM, and until now the only ways out of the app were a Google Doc or a CloudKit share to another ForeverLM user. Publish to foreverlm.com… in the Doc's overflow makes it an unlisted page at `foreverlm.com/d/…` that anyone with the link can read. The Doc stays a Doc, with its reference cards, Add to Sources controls and chats, and the page is a rendering of the same Markdown by the site itself: cited sources stay as links, a line that is only a link is drawn as a reference card, ForeverLM's private links unwrap to their text, attached pictures are left out, and no script can run in a reader's browser. Once published the page carries a small globe beside the title, and a Published submenu holds Copy Link, Open Page, Update Page… (the address never changes) and Unpublish….
- **Publishing belongs to your account.** It is tied to the Sign in with Apple in Settings → AI, so only you can change or take down a page, and a signed-out Mac is told where to sign in. Web Studio offers the same actions in the Doc dialog, and assistants get `publish_doc` and `unpublish_doc`, so a research agent that has just written a report can hand back its link. Each account can publish up to a hundred pages of up to a megabyte of Markdown.

## 0.16.0 (build 57) — 2026-09-05

**Highlights:**
- **What you learn in a chat comes back in tomorrow's Memory review.** A chat only nudged which sources the review picked; nothing said in it was ever asked back, so a conversation that worked something out was gone the next day unless a source in the library happened to cover it. An ordinary chat you took part in — not a memory review, not a graded quiz, not a scheduled task's output — now enters the review as material of its own once ForeverLM has said enough in it: its ideas are drawn from the transcript, it is asked back the day after with the same unaided contour a source gets, and it climbs the same ladder on the same grades. The review's brief tells the tutor it is a conversation, so the question is what you took away, not what a source said. The Memory row's count includes chats, and the phone prepares the same review from the same chats.
- **Scrolling a chat no longer jumps.** A chat opened from history landed at its bottom with every row above unmeasured; each opened at one line as it scrolled into view, and the height WebKit then measured was held until the scroll stopped and applied all at once, moving whatever was under the pointer. A row now opens at an estimate from its text, its first measurement lands at once, and a change to any row above what you are looking at is scrolled past in the same layout pass that resizes the transcript, so the content on screen stays where it is — the scroll anchoring a browser does. A reply still streams at full speed, and its resizes still wait while you scroll.
- **A chat on a Project or on a paper can read Slack.** Those chats carry a small tool surface, and Slack was not on it: asked about a PDF posted in a channel that week, the chat searched the library nine times, found the paper's stub and never read the channel. The Project and source chats now list channels, read them live, and attach a posted PDF to the paper it belongs to, with the same guidance the general chat had. The Slack tool rows are named in the transcript.
- **Sources cited inside a Doc's sentences stand beside the paragraph.** A research report an assistant writes cites as it goes — `[Phase 2a paper](…)` at the end of the claim — and those links were plain blue text: to see what a paper was, or to add it, you followed the link out of the app. Every paragraph that links to the web now carries a stack of cards in the right margin, one per source in the order cited, each drawn the way the Sources sidebar draws a row: the picture, the title, a quieter line of what it is (author · venue · year for a paper, the site for a page) and, at the trailing edge, a filled check that opens a source you already have beside the doc, or a plus that adds one you don't through the same import as the reference cards. A source not yet in your library reads its own page's title and metadata — a journal article's citation tags, a company page's title and site name — so the card tells you what you would be adding. Hovering a card underlines the words that cite it. The prose is never reflowed: the stack sits at the top of its paragraph, or steps down past the stack above it when two would collide, and the page moves over to make room for the column — in a pane that cannot hold both, the page narrows first, and in one too narrow for either the cards step aside and the links stay where they were. The Markdown is unchanged, and `create_doc` and `write_doc` now tell assistants that an inline citation earns the same card as a reference line.
- **Reference cards in a Doc carry the source's picture.** A card stood on its title, a detail and the site, which across a research report's hundred and fifty references reads as a wall of titles; every other place that stands for a source — the sidebar row, the References shelf, a chat citation — shows its picture, and now the card does too. A source already in your library shows the library's own artwork: a paper's first page, a chapter's cover, a podcast's art, a video's still. A source you don't have yet shows a link preview — the page's own preview image where the page declares one, otherwise the site's icon, small — so a nature.com card and a company page still tell apart before you decide to add either. A card with nothing to show carries its family's glyph in the family's colour. Previews are fetched once per address for the life of the app and read only the head of a page; an address that names a PDF is never downloaded, and its card shows the site's icon instead. Pictures arrive after the library's answer, from the top of the doc down, so a long report fills in as you read rather than all at once at the end.
- **Slack stays connected across restarts and updates.** The Slack connection lives on your ForeverLM account, but the Mac reaches it with its Sign in with Apple session, and that session lasted thirty days with no way to extend it: a Mac signed in on day one found a dead session at its first launch after day thirty, Slack showed **Not connected**, and every ForeverLM AI request stopped until the Apple sheet was completed again. The app now renews the session itself, at launch and when it comes to the front, once the session is into its second half, so a Mac or iPhone opened at least once a fortnight never lapses. A device left closed for more than thirty days still signs in once.

**Version:** the minor version moves to 0.16.0 because the release adds new behavior to the app; the MCP tool contracts, the knowledge-base schema and the sync format are unchanged.

## 0.15.0 (build 56) — 2026-09-05

**Highlights:**
- **Restart on an update brings back the exact view you were in.** Pressing Restart in the sidebar's update pill reopened the app's layout with fresh panes: the Reader on nothing, the Chat on its welcome screen, Docs on the first doc, Sources on Articles. Each window now also records what it was showing — the source in its Reader, the chat in its Chat pane, the doc in Docs, and the Sources tab — and the relaunched build puts all of it back, with the tab that was in front still in front. The same happens after the Full Disk Access relaunch. An ordinary quit is unchanged, and named workspaces still carry only the arrangement. A Docs pane rebuilt by a layout change also comes back to the doc it showed rather than the first one.

**Version:** the minor version moves to 0.15.0 because the release adds a new behavior to the app; the MCP tool contracts, the knowledge-base schema and the sync format are unchanged.

## 0.14.0 (build 55) — 2026-09-05

**Highlights:**
- **References in a Doc are cards, and a paper you don't have is one click from your library.** A line that is nothing but a link — the reference list under a research report an assistant wrote, an item in a reading list — is now drawn as a compact card: the title, a quieter detail such as `— Nature, 2024`, the site, and what your library says. A source you already have carries a filled check that opens it beside the doc; one you don't offers **Add to Sources**, which files it the same way pasting the address would, shows a wait while a paper's PDF and metadata are fetched, and then turns into the check. Matching uses the library's own identity rules — the address, its DOI including a saved preprint's journal DOI, or its arXiv id — so the same paper linked three ways is one paper. The Markdown stays an ordinary link, so nothing new is stored and the doc reads unchanged everywhere else; the `create_doc` and `write_doc` tools now ask assistants to write references in this shape.

**Version:** the minor version moves to 0.14.0 because the release adds a feature to Docs and changes what the `create_doc` and `write_doc` tool contracts ask for; the knowledge-base schema and the sync format are unchanged.

## 0.13.0 (build 54) — 2026-09-05

**Highlights:**
- **Slack is read, never saved.** A Slack thread could be filed into the library as a source of its own, and that turned out to be worse than nothing: a chat asked about a channel found the saved copy, searched no further, and reported an August thread as the current state of Slack while the September primer sat unread. The Slack source type, its sidebar tab and the tool that filed threads are gone, and the saved threads leave the library on first launch. Slack is one thing now: the connector, which reads an enabled channel live each time a chat asks and stores nothing. A PDF posted in a channel is still filed as the paper it is.
- **The model menu in a chat no longer tells a signed-in account to sign in.** The picker opened on "Sign in with Apple to choose a model" for an account whose chats were going through fine. Every picker began by asking Ramp Router for its catalog before it had read which router the account actually uses; with Ramp's key deactivated that request failed, and the failure emptied a menu that OpenRouter had already filled. The picker now starts from the account's router and asks Ramp for nothing while another router is in charge, a Ramp answer that lands after the router has changed is discarded, and an empty menu says what it means — "No models available right now" — with the sign-in line kept for a Mac that has no ForeverLM AI session at all.
- **A linked Google Doc is all Google's page.** The pane carried a slim row of ours — the Docs mark, Open in Browser and a menu — above Google's own toolbar, and its margins framed the page on all four sides. Google's chrome already names and edits the doc, so the row is gone: the web view starts at the top of the pane and, with the pane to itself, runs edge to edge. Its actions — Add to Chat, Refresh Text Copy, Open in Browser, Copy Link, Reload, Unlink, Remove from Docs — live in the Docs pane header, in the slot the Markdown editor keeps for its formatting menu.
- **Dropping a book into a chat loads as much of it as the model can hold.** Chapters loaded in full until a fixed 64,000-character budget ran out, so a 21-chapter book showed "4 in context" on a 256k-token model. The budget is now half the selected model's input budget, refreshed whenever the model changes and before any source text is loaded; the 64k figure remains only for a model with no published context window.
- **First launch on the iPhone starts syncing straight away, and says what it is doing.** The narration scan used to run before the library sync and, on a phone that had not yet materialised the shared iCloud audio tree, blocked it for as long as iCloud Drive took, leaving the setup screen on "Connecting to iCloud…". The two now run side by side: the library walk starts at once and the narration badges land when the manifests arrive. Once the library is in, the remaining scan reports itself — "Checking for narrations · n of m sources" with a real bar — instead of "Syncing your library" with no numbers behind it.

**Version:** the minor version moves to 0.13.0 because the release changes the public surface: the knowledge-base schema moves to 92, which retires the Slack source type and drops its `slack_messages` table, and the MCP surface loses `add_slack_thread`; `list_slack_channels` and `read_slack_channel` are unchanged, and `get_app_context` is no longer offered to in-app chats while staying on MCP. The sync format loses only the retired Slack tab's pin preference.

## 0.12.1 (build 53) — 2026-09-05

**Highlights:**
- **A PDF posted in Slack now completes a paywalled paper.** Two things stood between the file and the library. A Slack connection made before ForeverLM could read files was answered "not found"; the gateway now says what to do — reconnect once — and the Slack connect page shows a **Grant file access** link that takes you straight to Slack's consent screen. And a PDF that arrived for a paper already listed was turned away as a duplicate even when that entry was a paywalled stub with no file; the importer now attaches the file to that paper, extracts its text and metadata, and clears the paywall mark. A paper that already has its PDF keeps the duplicate answer.
- **The Memory badge counts only a review that is running.** The red badge stood on the rail for any day with something due, before you had started and, for a review that ran before the goal existed, after you were done. It now means one thing: minutes still to go on a review that is on screen, then the flame and the streak. Clicking **Memory** gives the window over to the review — the rail, Sources and the other tabs step aside until it ends, and the review's header carries the countdown and the ✕ that ends it; the first time, a sheet explains this. The iPhone's Memory card reads the same rule.
- **First launch on the iPhone says Get started, not wait.** The first-sync screen was a spinner and a record count on a black canvas, which read as the app being stuck. It is now a welcome with a prominent **Get Started** button; the sync readout drops to a small card beneath it with the step, the live count and a progress bar when there is one.

**Version:** the patch version moves to 0.12.1 because the release fixes and refines what 0.12.0 shipped; the knowledge-base schema, the sync format and the MCP tool contracts are unchanged. Slack's connection gains one answer, `slack_reconnect_required`, on the file route.

## 0.12.0 (build 52) — 2026-09-05

**Highlights:**
- **Memory has a daily goal, and a streak.** The time each day set in Settings → Memory is now also the day's goal: **Memory** in the rail carries a red badge with the minutes still to go, and the badge counts down only while today's review is on screen and you are actually at it — typing, sending, picking a chip, scrolling, or reading a reply as it streams; a review left open on a desk stops counting after a minute and a half. When the goal is met the chat celebrates once, the badge becomes a flame with the number of consecutive days done, and the streak carries across the Mac and the iPhone, which keeps the same clock on its Memory card.
- **A PDF posted in Slack can be filed from the chat.** `read_slack_channel` used to reduce every message to its text, so a paper dropped into a channel as a PDF with no words was not even reported, and nothing could fetch a Slack file: its private address needs the workspace credential, which lives only on the gateway. Every attachment is now listed under `files` with its name, type, size, permalink and a `download_url` that ForeverLM's gateway serves as you, from channels you have enabled, without keeping a copy. From a chat inside the app that address completes a paywalled paper with `attach_pdf_to_paper` or files a new one with `import_paper_from_url`, whose new `source_url` makes the file's permalink the paper's canonical address; the chat is told never to send you off to download the file yourself. A remote assistant can list the files but not file them. The Slack app asks for `files:read` on your own token, so a workspace connected before today reads files through the bot until you reconnect at app.foreverlm.com/slack-connect.
- **An iCloud blip no longer switches automatic audio off on the iPhone.** The phone checks your paid-voice consent before each automatic audio pass and read "iCloud could not be reached" as "consent withdrawn": it tried to turn every automatic audio switch off, that write failed on the same outage, and the failure came up as a warning over your sources saying the setting could not be checked and no request was sent. A pass that cannot reach iCloud now stops quietly, generates nothing, changes no switch, and tries again on the next event; a genuine failure to turn the switches off says what it means.
- **A finished audiobook shows on the iPhone.** In Sources → Books, a book whose every chapter has read-aloud audio — narrated on the Mac, by an assistant, or on the phone — carries the headphones its chapter rows already wear, so you can see which books are ready to listen to without opening them. A chapter whose audio has not downloaded yet still counts; playing it fetches the audio.
- **New Doc and Link a Google Doc are two buttons.** The `+` at the top right of the Docs pane opened a menu with both; now the plus makes a new doc in one click and the Google Docs mark beside it links a Google Doc, so neither is hidden behind the other.
- **Generate a course from a topic.** **Generate**, beside **New Course** in the Courses tab, takes a subject — *mitochondrial transplantation* — and a line about what you already know, searches your library for everything that bears on it, optionally researches the live web and imports the pages it cites, and plans one curriculum over the result. Each module becomes a lecture holding its readings, a written lesson grounded in those sources, and an exercise sheet, all saved as course material you can read, review in review chat, and schedule. Turn on **Schedule** and a Project named after the course is created with one module placed every few days. Two new AI tasks, **Course Planning** and **Course Lesson Writing**, pick their models in Settings → AI Models like every other step. Assistants get the same through the new `generate_course` MCP tool.
- **Leaving a source on the iPhone no longer warns that an operation was cancelled.** Opening an article, post, chapter or a chat about one puts the source on today's calendar with a write to iCloud. Leaving the screen before that write came back cancelled it, and the cancellation was shown as a warning over the next screen — *Source activity could not be logged: Operation … was cancelled*. The write now finishes on its own after the screen is gone, and a write iCloud itself cancels is retried the next time the source is opened instead of being announced.
- **Podcast transcripts read as a conversation on the iPhone.** Each speaker's turn sits under their name with a mark in that voice's colour, the way the Mac's transcript reader lays them out, instead of the `[SPEAKER_2]` and `**Name:**` labels the import wrote being printed as text. The names inferred or edited on the Mac are the ones shown; a show with a single voice drops the repeated label and reads as prose; show notes, chapter headings and anything else outside a speaker's turn render as before.

**Version:** the minor version moves to 0.12.0 because the release adds features and changes the public surface: the knowledge-base schema moves to 91 with one new table, `memory_review_activity`, and the sync format gains one record type, `MemoryReviewActivity`. The MCP surface gains `generate_course`, `read_slack_channel` answers with `files`, `file_count` and a `files_note`, and `import_paper_from_url` accepts an optional `source_url`; every addition is additive and no existing tool contract changed.

## 0.11.0 (build 51) — 2026-09-05

**Highlights:**
- **The review shows where it moves to the next source.** When the memory tutor turns from one source to the next, the transcript gets a heading with that source's thumbnail and title at the point of the switch, and the chip for the source under review is ringed in the strip above and scrolled into view. Until now the strip ticked a checkmark at the top while the question at the bottom changed subject mid-reply, and nothing said which was which.
- **Click a source chip to steer the review.** A click on a chip in the strip turns the tutor to that source: a source already checked off gets a deeper probe, one still waiting is taken next. **Open in reader** is in the chip's right-click menu.
- **Yesterday's reading always gets its first pass.** Today's memory review used to fit the daily time budget by dropping sources, so a heavy day of reading came back as a review of five, most of them repeats. A source you took in since yesterday and have not yet discussed is now always in the review; the budget decides how deep each one goes, and the tutor names anything that did not fit.
- **Reading counts as reading again.** How far you got in an article, paper, book chapter or video is recorded as you scroll, turn pages or watch, so the review can tell a source you read from one you glanced at. Opening a source for a moment records nothing; thirty seconds on screen, or moving through it yourself, does. This had shipped on 2026-08-27 and was lost in a merge the next day, which is why the review saw none of the past week's reading.
- **A day's review is titled by its full date.** The chats under **Memory** in the rail read **5 September 2026** rather than **Memory · 5 Sep**; the row above them already says Memory. Reviews from before this change show the same way.
- **The Read Aloud player sits in the reader.** The playback bar used to span the bottom of the whole window whenever anything was being narrated, even with the chapter open in front of you. It now sits at the foot of the reader that shows the narrated source, and the window-wide bar appears only when that reader is gone — another source opened, the reader closed, Chat in front — so the audio always has a visible pause and stop, and never two sets of controls.
- **A publisher's picture-drawn Δ stays in its equation.** Some EPUBs draw Greek letters and arrows as tiny images dropped into the sentence — every Δ in *The Vital Question*'s ΔG = ΔH − TΔS is one. The reader treated each as a figure and centred it on its own line, so the equation ran to six lines and the paragraph after it broke wherever a delta appeared. An image that sits in running text and is no taller than a couple of lines now flows inline, on the Mac and the iPhone; a chapter ornament or a real figure in its own paragraph is still a block.
- **Back and forward work again while reading a book.** Docked in a Studio window the reader's toolbar sits in the titlebar band, where the back, forward and **Add to Sources** buttons lit up on hover but the click went to dragging the window. They now take the same path as the Contents and close controls beside them.
- **A linked Google Doc no longer repeats its title.** Google's editor already shows and edits the title, so the row above it now holds only the doc's actions.

**Version:** the minor version moves to 0.11.0 because the release adds features — the source headings and chip steering in the memory review, and the memory review's new first pass over yesterday's reading. The knowledge-base schema, the sync format and the MCP tool contracts are unchanged.

## 0.10.0 (build 50) — 2026-09-04

**Highlights:**
- **Ask your assistant to generate audio.** Three new MCP tools let Claude, ChatGPT or any connected assistant narrate your library: `generate_source_audio` takes sources, whole books (chapters in reading order) or every source of a type — "generate audio for all my books" — with the voice chosen in Settings; a run that costs money is quoted first and starts only after you agree, a free voice starts at once. `get_source_audio_status` reports what is generating, queued, ready or failed, and `cancel_source_audio_generation` stops it.
- **A progress panel while audio generates.** The sidebar shows each book being narrated with a bar, the chapter in progress and a Stop button, from the book's **Generate Audiobook** item as well as from an assistant, and reports the tally when the batch finishes. A chapter row shows a spinner in place of its speaker badge while its own audio is being made.
- **A chapter names its book, not a UUID.** The Now Playing line under a chapter's title showed the book's internal group id for imported books; it now shows the book's title, in the player and in the synced audio a chapter carries to other devices.
- **iPhone playback waits for the whole chapter.** A chapter still arriving from iCloud could be handed to the player half-downloaded, which failed with a bare "The operation could not be completed"; a chunk now counts as playable only once iCloud reports it downloaded, so the download bar shows instead.

**Version:** the minor version moves to 0.10.0 because the MCP surface gains `generate_source_audio`, `get_source_audio_status` and `cancel_source_audio_generation`. The addition is additive: no existing tool contract changed, and the knowledge-base schema and sync format are unchanged.

## 0.9.0 (build 49) — 2026-09-04

**Highlights:**
- **A doc can link to another doc or a Project.** Drag a doc from the Docs list, or a Project from the navigation rail, onto an open doc and a link with its title is written where the pointer was. Hover the link for **Open doc** or **Open Project**; the doc comes forward in Docs, the Project opens in Projects, and the same addresses open from a chat reply.
- **A doc's Projects are managed from the doc.** A **Projects** checklist in the ⋯ menu above an open doc, and in a row's right-click menu in the Docs list, files the doc under any Project or takes it out of one. Until now the Projects were set when the doc was created and only the doc tools could change them.
- **Find every source that mentions an exact word.** `search_sources_keyword` sweeps the whole library for a word or phrase as a case-insensitive substring and returns all of it, most mentions first, with passages showing the word in place. Semantic search could not answer this: it tokenizes, so `uncoupler` never matched a paper that only said `uncouplers`.
- **Generate a whole audiobook in one click.** A book's right-click menu has **Generate Audiobook**: one price, one question, and every chapter that still needs audio queued in reading order. Narration was one chapter at a time until now.
- **Open in Other Window works past the Reader.** A doc, a Project, a chat and today's memory review can each be sent to another Studio window, not only a source.
- **A source dragged into the chat no longer opens on the way.** Dragging a video transcript to the composer used to open the video first, with no way to avoid it.

**Version:** the minor version moves to 0.9.0 because docs gain a linking feature, the doc tools' descriptions change, and the MCP surface gains `search_sources_keyword`. The addition is additive: no existing tool contract changed, and the knowledge-base schema and sync format are unchanged.

## 0.8.0 (build 48) — 2026-09-04

**Highlights:**
- **Deep Research works like a research agent.** A visible plan, web search on every step of the reply (up to forty steps), pages and online PDFs read in full with a new page-reading tool, working notes kept in a Doc, and a complete cited report written into a "Research: …" Doc; searches and page reads show as activity rows, and every page searched or read is listed under the reply with an Add button that runs the Reader's "Add to Sources" import
- **A Google Doc can live in the Docs pane.** "Link a Google Doc…", in the menu behind the + at the top right of the pane and in its empty state, shows Google's own editor inside the pane with a read-only text copy for chat and review, and "Convert to Google Doc…" turns a doc you wrote into one; "Unlink from Google Docs…" is the way back
- **The context gauge trusts each model's published window.** The chat's gauge and trimmer use the model's published context window, or none, instead of a guessed default, so GPT-5.6 Sol's 256k window is no longer read as 128k
- **Drop docs and sources anywhere on a chat.** The transcript and the composer both take the drop, and a doc's title can be dragged as well as its row
- **/source and /doc search as you type.** Both commands in the composer search your library and Docs in a popup; "Open in Other Window" is the one way to read a source in another window; Settings → Memory gains a daily time budget the review is planned to fit
- **The chat's doc tools have plain names.** They are list_docs, create_doc, read_doc, write_doc, update_doc, list_doc_chats, link_doc_passage_to_chat and unlink_doc_chat, and the activity rows say "Listed docs" and "Read doc"

**Version:** the minor version moves to 0.8.0 because the knowledge-base schema moves from 89 to 90 (a linked Google Doc's edit URL on a doc) and the chat's doc tools change name; the MCP tool contracts are otherwise unchanged, and the sync format is unchanged.

## 0.7.0 (build 47) — 2026-09-04

**Highlights:**
- Today's memory review is one review on every device: the Mac's Memory row, a new Memory card on the iPhone's Home screen, and "start my review" in either voice tutor open the same chat from the same synced record, with the same plan, words, Go deeper and Next chips, and checkmarks
- The review can be ready before you click: "Have today's review ready" in Settings → Memory on the Mac and in the iPhone's settings prepares the chat at a chosen hour on whichever device is first, with the outcome shown in Settings and a Prepare now beside it; the daily reminder shares the switch and opens Memory
- The first time a review is planned live, the chat offers once to have it ready each morning; the status line now says "Planning today's review", and a source the model cannot turn into ideas is remembered for a day rather than billed again on every click
- The iPhone's item-based "Memory Review" button, its Siri command and its deep link now open the Memory card

**Version:** the minor version moves to 0.7.0 because the iPhone gains a review surface and its preparation. The sync format is unchanged — the phone reads and writes the session, idea and preference records the Mac already wrote — and the MCP tool contracts are unchanged; the realtime voice tutors gain one tool, `start_memory_review`.

## 0.6.1 (build 46) — 2026-09-03

**Highlights:**
- Fixed the Memory row crashing the app as it prepared today's review: a Release-only compiler miscompilation left every extracted source unaccounted for, and the same shape is corrected everywhere it appeared
- GPT-6 Astra joins the OpenAI group of the model picker on Mac, iPhone and Web Studio, with the Extra High and Max reasoning levels it introduces; GPT-5.6 Sol stays the OpenAI default until OpenAI opens Astra to every API account
- The chat rail highlights a chat only while it is showing, so opening Docs or Projects no longer leaves two rows lit
- A grounded passage in a doc is marked by a hairline in the margin rather than a dot beside the bullet
- On the iPhone, every source list has a search field and the reader has Find, and Now Playing shows a paper's first page or the book's cover as its artwork

**Version:** the patch version moves to 0.6.1: nothing in the sync format, the local schema or the MCP tool contracts changes, so the new model and the iPhone search ride along with the crash fix rather than warranting a minor bump.

## 0.6.0 (build 45) — 2026-09-03

**Highlights:**
- A Memory row in the rail, below Docs, starts today's memory review as a chat: one review per day over what you took in yesterday, what is due again, and one bridge from further back. Each source opens with a free recall of its main points, the tutor grades which of the source's ideas came back, and Go deeper and Next chips under the reply let you steer; a source's next review date follows how much of it you produced unaided
- Chat searches the web when a question needs it (on the Anthropic, OpenAI, xAI and OpenRouter routes; Gemini stays off the web), and when a chat brings up a paper the library does not hold it offers to add it and finds the DOI or publisher page itself
- A chat citation into a video, podcast or recording carries the moment (`[2 · 12:34]`) and seeks the player there, and "show me the slide that shows X" works for videos and recordings
- Cmd+F finds text in a doc
- Settings → Connectors says whether Slack is connected, beside X, YouTube and Google Drive
- Scrolling back through a chat while it is still answering is smooth, and a chat opened in a different Studio window than the one you clicked in says so
- Fixed a relaunch multiplying the Studio windows it put back, an accessibility crash on the answer timestamp, a click in the sources list stalling the app, podcast transcript formatting that thought for minutes per chunk, and a paywalled paper import that dropped the paper instead of adding it

**Version:** the app moves from 0.5.0 to 0.6.0 because the release changes the sync format — memory ideas sync as a new record type, and the local schema advances to 89. Every release now changes the marketing version: minor for features or a public-surface change, patch for a fix-only release.

## 0.5.0 (build 35) — 2026-08-31

**Highlights:**
- Every center pane can be closed, including the last one: Docs, Tasks and Projects keep their close control when they are the only pane, and closing one lands on the chat greeting rather than an empty reader
- The chat says what it is doing while it does it, and a turn no longer ends on a promise it never kept when the model's tool call is malformed
- A Project chat can read your own library
- A citation opens in the Reader window that already has the source, and clicking one no longer closes the Sources panel
- The transcript holds still under a scroll already in progress, a doc's paragraphs get their leading back, and the chat's copy button no longer slides under the pane's pin
- The voice screen no longer shows a healthy session its own protocol errors, and the ended voice card no longer carries the model's grading prose
- Dictation uploads the audio it needs instead of four copies of it
- Signing in on foreverlm.com works in browsers that partition third-party storage: the session reaches Studio instead of silently bouncing back to the marketing site
- The navigation rail's trailing icons light up under the pointer, and the desktop no longer shows through the rail

## 0.5.0 (build 34) — 2026-08-31

**Highlights:**
- Fixes build 33, which was notarized but refused to open. Everything below shipped in that build and arrives here intact.

## 0.5.0 (build 33, withdrawn) — 2026-08-31

**Highlights:**
- Zoom joins Google Meet and Gemini in Meetings: one tab per meeting with the provider as a badge, the transcript kept as its own artifact, recording-only and notes-only meetings transcribed, and slides read off the recording rather than only off YouTube
- A meeting session gets a picture instead of a glyph — the thumbnail Drive already made, a frame from a recording already on the Mac, or, once switched on in Settings → Images, one drawn from what the meeting was about
- Slack is now a connector a chat can read: connect a workspace from the web, and an assistant reads the channels you enable
- Reader highlights and notes are open to MCP: an assistant can read what you marked, search every mark in the library, add or rewrite one, and file what it read into the library
- Search matches what you meant: text is analyzed on the way into the full-text index and queries are tokenized the same way, so a hyphen no longer decides whether a source matches
- A source dragged onto a doc attaches to the passage it is dropped on, and the passage's source picker opens on the words it highlighted
- The daily review is drawn from what you actually read or heard recently
- The voice orb is the ForeverLM mark, filling like a pipe while a session connects
- Billing fixes: the comped monthly ceiling is gone, a spent comp falls back to your own balance, one metering failure no longer locks you out of AI, and a call that consumed nothing is no longer counted as spend
- Sync fixes: the library's records arrive before its gigabytes, sync starts once the local library is on screen, a migration-sized backlog is paced so CloudKit stops rate limiting it, and assets are named after their content so rebuilds reuse them
- Sign in with Apple no longer greets you as FeynmanLM, a re-issued Apple identity is handed back the account it left behind, and an existing Keychain vault is actually adopted
- Clearer errors: an unreachable iCloud is no longer blamed on your model settings, a failed provider's raw payload is no longer shown as the error, and the phone no longer shows the same error twice
- Papers keep their own colors in Dark Mode, the reader keeps its loaded page across a remount, Studio panes move on a swap instead of rebuilding, and both side panels are the same width
- Dictation and recording transcription can use different models

## 0.5.0 — 2026-08-29

**Highlights:**
- The product is now ForeverLM, with the iridescent infinity mark. An existing FeynmanLM library, Keychain vault, and iCloud Drive folder are adopted on first launch rather than left behind
- Studio panes can all be pinned at once. Opening something new then adds a third pane instead of stealing one of the pinned ones, and multi-display workspaces are saved and restored
- Replaced the Schedule pane with a plan you can edit and a history of what was actually read or heard, instead of treating every opened source as done
- Renamed Notes to Docs. Sources attach to a passage rather than appearing as chips in the prose: a margin dot marks a grounded paragraph, hovering underlines the covered words, and the References shelf shows only what the selected passage stands on
- Typing `@` in a doc no longer opens source search; `/source` still cites a source by name, and a whole book can be attached as one reference
- Papers and articles follow the reader's dark mode even when the original page has none
- Search from the sidebar looks inside sources, not only titles
- Automatic audio can be filtered in natural language, and X posts archive as offline thread captures
- Google Drive meeting recordings play through the connector session, import shortcuts and native transcript Docs, transcribe recording-only or notes-only meetings, and can discover papers mentioned in the meeting
- Every new account starts with a $1 AI balance, granted once after Sign in with Apple
- Fixed the Docs source picker beachball on open, strict `/source` filtering, empty Google Drive meeting folders, and a host of Studio, reader, CloudKit, and iPhone workflow bugs

## 0.4.4 — 2026-08-23

**Highlights:**
- Prevented large paper and article pages from hanging during metadata extraction when opened or fetched

## 0.4.3 — 2026-08-22

**Highlights:**
- Eliminated CloudKit self-echo sync storms that could stall the main thread and beachball the app
- Fixed Safari Reading List access, reconciliation, onboarding, and ForeverLM-owned read state
- Added shared X authorization with event-driven bookmark refresh
- Added related Project context across Mac and Web Studio
- Improved book file drops, import feedback, cover resume behavior, and contents navigation
- Prevented Finder PDF drops from aborting the app

## 0.4.2 — 2026-08-22

**Highlights:**
- Added **Shallow Read** for a fast, selective grasp of a source and **Deep Read** for careful, source-grounded study, with the same modes on Mac and Web Studio
- Moved iCloud sync status out of the Studio sidebar and into Settings, kept healthy background activity silent, and stopped CloudKit session conflicts from entering a retry loop
- Replaced the oversized update notice with a compact sidebar affordance and showed the crown consistently for every complimentary account
- Repaired mojibake in archived article text across Mac, iPhone, and Web readers, and limited pinch zoom to the reader instead of scaling unrelated app chrome
- Stopped repeated local-file access prompts and suppressed harmless Safari Reading List permission warnings while keeping genuine access failures visible
- Improved source ingestion with reliable Figshare article-title extraction and refreshed Web Studio reader caches for corrected content

## 0.4.1 — 2026-08-21

**Highlights:**
- Added synced highlights and notes to Mac and Web readers, including CloudKit-backed selection restoration and cross-device updates
- Synced archived article reader documents so rich article layouts survive across devices, with stored-text and live-web fallbacks when an archive is unavailable
- Made Apple Podcasts ingestion event-driven and durable: library file changes trigger sync, missing Apple transcripts are transcribed, and queued work resumes after interruptions
- Hardened CloudKit recovery with bounded retries, quarantine for rejected records, monotonic progress, and clearer status messages
- Fixed reader navigation and interaction across Mac and Web, including first-click opening, source reselection, back navigation, pointer-aware pinch zoom, adaptive toolbars, titlebar clicks, and full-screen chrome
- Recorded reading and listening activity consistently across tutor surfaces, including listened book chapters and externally supplied activity dates
- Grouped book chapters under shared artwork in Projects and resolved project covers from the same synced artwork
- Opened Sign in with Apple directly from the Mac app and eliminated transient Full Disk Access warnings
- Read-aloud's default model now declares the 70+ languages Google publishes for Gemini 3.1 Flash TTS instead of claiming every language there is, so unsupported source languages can be routed or reported correctly

## 0.4.0 — 2026-08-19

**Highlights:**
- Read, hear, and answer in the learner's own language rather than in English, with read-aloud recognizing when a source is not in English and narrating it with a voice that speaks that language — asking first when none does, rather than billing for words read with the wrong pronunciation, and letting Vision detect a scanned page's language instead of guessing it
- Made credit arriving the thing that resumes work an empty balance parked, and stopped treating a blank a paper's document never prints as a failed ingestion
- Made read-aloud a first-class way to take a source in: generation survives a dropped connection, continues in the background, resumes where a listener left off, opens with short chunks so playback starts sooner, and states its price — per book rather than per chapter — before it is switched on
- Extended opt-in automatic read-aloud to every reading type, so books and courses are each their own choice alongside articles and papers, and a source the phone cannot narrate yet no longer blocks the rest of the pass
- Rebuilt review around a cohort of what you actually read rather than a deck of ideas, with consumption measured by how far a source was genuinely taken in
- Gave Notepad a clean writing canvas that opens the existing source-grounded Chat beside selected text, plus Obsidian-style Markdown editing and an inline slash-command palette at the caret
- Made saved sources genuinely available offline on iPhone, including papers whose document cannot be reached, with one menu row for downloads and a clear reason when a save fails
- Synced generated audio, course material, and listening completion across Apple devices, and showed iCloud progress as a pie that fills as it catches up
- Added a friends-and-family comp list to managed AI: a named tester's usage is paid for rather than billed, capped at a monthly allowance they cannot raise, with their text models routed through Ramp Router, and a badge beside their name in the sidebar that says what the comp covers this month
- Let an operator add balance without paying, reconciled the server ledger when credits run out, and stopped paying the cache-write premium on prompt prefixes nothing can read
- Removed the one-time $5 promotional starter balance for new accounts. New accounts start at zero balance and must top up before using managed AI. Existing balances and historical allowance ledger entries are unaffected
- Restored an in-app Google Drive connection for meeting folders, with Google's folder picker, narrow `drive.file` access, secure token storage, and event-driven refresh, and taught the reader to open Google Sheets and Slides links
- Published the official Grok Build plugin and marketplace listing
- Stopped the paper metadata gate from withholding a source's own text, stopped calling a resolved paywall "Ready", and let a running batch check be stopped
- Gave the reader link context menus that do what they offer, in books as well as articles, and kept links working in archived web articles
- Separated iPhone and CarPlay chats in the sidebar, stopped stalled CarPlay voice capture safely, and gave iPad a home surface composed for its canvas
- Made an available update announce itself: the Mac app now checks hourly and on every launch rather than once a day, and posts a notification you can click to install, instead of relying on a pill in a sidebar you may have hidden

## 0.3.0 — 2026-08-15

**Highlights:**
- Added a synced Notepad workspace for Markdown artifacts, with autosave, heading-derived titles, slash commands, split-view navigation, direct creation, and bounded Web Studio editing
- Added opt-in automatic read-aloud preparation for ready articles and papers, with synced settings across Mac, iPhone, and Web Studio
- Brought Web Studio and macOS into closer parity across Projects, Schedule, source management, reviews, Deep Research, Calendar export, and reader state
- Shipped the public MCP gateway that Claude, ChatGPT, and Grok connect to, and submitted the shared 25-tool ChatGPT and Codex plugin for review
- Made hosted MCP a complete Learning Journey control surface, including review transcripts and correct Project completion when scheduled work is reopened
- Improved iPhone Project, Schedule, source archive and revival, listening, reading, and cross-device relationship behavior
- Distinguished listened sources from read sources across library filters and progress
- Removed orphaned image, diagram, static flashcard, retired provider, and dormant overnight-audio paths
- Fixed portable URL and DOI identity convergence plus Project, Schedule, activity, chat, artifact, and review relationship preservation across clients
- Removed the direct Meta API starter-credit trial; Muse Spark remains available through the managed first-party Meta route
- Added one account-wide Ramp Router switch that narrows Settings to Ramp's active, fully priced catalog and keeps exact fail-closed cost accounting

## 0.2.0 — 2026-07-21

**Highlights:**
- Made pricing purely usage-based: the app is free to download with nothing to unlock or subscribe to — you pay only for the AI you actually use (provider API rates + 15% in the app, 1¢ per MCP tool call), drawn from one prepaid dollar balance with a $5 free allowance for new accounts, optional auto top-up, and per-chat costs visible in the context gauge
- Consolidated every AI call onto OpenRouter as the single rail — one searchable model directory with live list prices grouped by maker, covering chat, transcription, and text-to-speech; retired the Cloudflare AI Gateway hop and the direct DeepSeek, Moonshot, and Together hosts
- Redesigned Studio navigation: a left rail with per-project chats, source tabs in the titlebar band, center tab groups you can drag and split like an editor, a docked chat panel, and a Projects gallery page
- Rebuilt Projects around outcomes: timebound Goals created through chat, standing Instructions the model follows in every Project chat, key research questions as a first-class attribute, and a Goal path that reads straight off the Schedule (the separate AI-planned day arc is gone)
- Upgraded chat: web search, slash commands, live markdown streaming, visible tool-call chips, a rolling history summary with automatic tool-result compaction, and no per-turn tool ceiling
- Hardened the chat harness: native tool calling, typed errors, full-turn cancellation, transient-failure retries, and fixes for lost replies and dead-end turns
- Wired prompt caching for every provider that discounts it, and surfaced cache and context-window usage in chat and settings
- Moved semantic search fully on-device (Apple embeddings fused with full-text search), with one shared ranking for the app and MCP
- Improved readers: a color theme setting that now defaults to light (no more inverted PDFs and articles), back/forward navigation, click-to-expand figures and tables, "Chat about this" on selected text, and Zoom recording transcripts
- Fixed a long list of main-thread hangs: chat switching, file pickers, CloudKit refresh stalls, sidebar and reader iCloud file checks, and text-selection freezes
- Added X posting, Google Docs drafting over MCP, meeting-file session grouping, and content fetching at ingestion so sources are ready the moment they're opened

## 0.1.0 — 2026-07-13

Versioning restarted at 0.1.0 to adopt proper semantic versioning. Earlier releases used a retired numbering scheme and have been unpublished; this release supersedes all of them (existing installs update to it normally).

**Highlights:**
- Added Meta's Muse Spark 1.1 as a text AI provider via the new Meta Model API — add a Meta API key in Settings and pick Meta for chat or background tasks (Meta's consumer chat app doesn't support MCP connectors, so it can't connect to ForeverLM directly)
- Added Gemini as a Read Aloud provider, with overnight batch audio generation at half price
- Added one-click approval for MCP connections in the app and a redesigned pairing consent page
- Made Sign in with Apple the primary unlock: your license follows your Apple ID, with self-serve device management and key recovery
- Overhauled read-aloud reliability: per-paragraph generation with retries, synced playback position, sleep timer, AirPods/system media controls, and a playback scrubber
- Moved the Google Drive connector to file-picker scope and YouTube to a ForeverLM-owned OAuth client
- Hardened the MCP server: hosted relay only, stricter auth, and friendlier client names
- Added an AI support agent on the website that can file GitHub issues for licensed users
- Added custom source ordering in Project pools and read-status/content-status filters in the sources sidebar
- Fixed several main-thread hangs (app launch, sidebar, EPUB chapter loads, thumbnail cache)
