---
layout: doc
title: Board
---

# Board

The Board is your own to-do board: cards in columns, **To do**, **In progress** and **Done**, plus any lists you add. Use it for anything you are working on, whether or not it is about a source, and for planning your day.

Find **Board** in the Space's sidebar, under Notebooks, or keep it on the icon strip like any other place.

## Lists

**New List** at the end of the columns adds a list of your own; it sits between In progress and Done. Its **⋯** menu renames it, moves it left or right among your lists, or deletes it. Deleting a list that still holds cards asks first, and its cards go with it. Once there are more columns than fit, the Board scrolls sideways. A notebook's Tasks board has the same lists, and a team notebook's lists are the whole team's.

## Cards

Type in **Add a card** at the foot of any column but Done and press Return; the field stays ready for the next one. **New Card** at the top of the Board puts the cursor in To do.

Drag a card to another column, or to a different place in its column. Right-click a card to move it to any column or list, or to delete it.

Click a card to open it. There you edit its title and notes, move it to another list, give it a due date, see and add its links, and see the time it has had.

## Time on a card

A card's time lives on your Mac's Calendar. Open a card and click **Plan a Session** to put a block for it on the calendar; the block's notes link the card. Any calendar block whose notes hold the card's link (`foreverlm://card/…`) counts, so a chat planning your week or day can put sessions on a card too. The card shows the time its past sessions add up to as a small clock chip, and its detail lists every session, past and coming; click one to see it in Calendar. When the card names one of your quarter's objectives, the session's notes name that objective and link the quarter's plan, so it lands on that context's calendar and counts toward the quarter in **Plan**. Clicking the card link in a calendar event opens the card.

## Taking a card into a chat

For an idea that needs an answer, hover a card and click the speech bubble, or right-click it and choose **Chat About This**. A fresh chat opens with the card's words ready under the composer; send it when you like. You can also drag a card onto an open chat, which adds its words after what you have typed. Once you send, the card shows a chip with the chat's name, and that chip (or **Open Chat** in the card's menu) brings the chat back. The link follows the card to your other devices.

## Putting an agent's result on the Board

Your scheduled tasks write a chat each time they run. **Tasks › Results** lists those chats newest first, grouped by day, with the first lines of what each found, the task that ran and the notebook it is filed under. Click one to read it, or right-click it and choose **Add to Board** to turn it into a card linked to that chat.

For work that goes back and forth, add a list named **To review**. The agent can leave a named link to its conversation in the card’s notes and move the card there after each pass. Open the link to review the work. Move the card to **In progress** to request another pass, or **Done** when you accept it.

An MCP client can find the list’s id with `list_notebook_tasks` and pass it as `list_id` to `update_notebook_task` for each handoff. Moving the card keeps its existing notes and links.

## Linking a card to chats, Pages and sources

A card can gather everything its work spans, the way an issue in a tracker lists its links. Right-click a card and choose **Add Link…**, then search your chats, Pages and sources (or narrow the list with **Chats**, **Pages** or **Sources**); click each one to link it. The picker stays open, so you can gather a whole packet of work in one go. Each link shows on the card as a chip: click it to open that chat, Page or source, or use its menu to remove it. The chat a card was taken into and anything it was already about show among the same chips. Links follow the card to your other devices; one whose chat or Page you deleted reads **Missing** until you remove it.

A card has a title, notes, an optional due date, and can point at a source or a Page. Moving a card into Done stamps when you finished it; moving it out clears the stamp.

## Planning the day

**Today** shows what belongs to today: cards in progress, cards due today or overdue, and cards you finished today. The count beside it is what is still open. A card you add or drop into To do while Today is showing is due today, so it stays in view. **All** shows every card.

Search filters the cards by their title and notes, in either view.

## People to reach out to

**Reach Out**, beside All and Today, is your list of people to get in touch with. Choosing it the first time adds a **Reach Out** list to the Board. Each card is a person: type a name in **Add a person** (or click **New Person**), put why or what to talk about in the notes, and give it a date to reach out by. The list shows the soonest first, so whoever is overdue is on top, and people with no date come last. The count beside **Reach Out** is how many are due today or overdue, and those people also show in **Today**.

When you have been in touch, right-click the person (or open the card) and choose **Reached Out**, then when to follow up: in a week, a month, three months, or not at all. The day goes into the card's notes as a line of its own, so the card keeps the history of when you were in touch, and the follow-up becomes the next date. To book the call or coffee itself, open the card and click **Plan a Session**. Move a person to **Done** to take them off the list.

An assistant over MCP can add someone too: `create_notebook_task` with `list_id` `bl_reach_out` and a `due_date`.

## Books and papers you want to read

**Want to Read**, beside Reach Out, is your list of what to read next. Choosing it the first time adds a **Want to Read** list to the Board. Type a title in **Add a book, paper or article** (or click **New Title**); it does not have to be in your library. Put who recommended it or why in the notes, give it a date if you want one, and drag the titles into the order you mean to read them.

For something already in your Library, right-click the source or the book and choose **Add to… ▸ Want to Read**. Its card carries a chip that opens it in the Reader, and a book is one card, not one a chapter. Adding something that is already on the list changes nothing.

Move a title to **Done** when you have read it. **To read** on Home is a different list: ForeverLM fills that one with what you saved and have not finished.

An assistant over MCP can add a title too: `create_notebook_task` with `list_id` `bl_want_to_read`, and a `source_id` when it is in your library.

## Conferences coming up

**Conferences** is your list of conferences, the next one first. Choosing it the first time adds a **Conferences** list to the Board. Type a name in **Add a conference** (or click **New Conference**), then open the card to fill in its **Location**. Its date is the day it starts: right-click the card and choose **Start Date**. A conference that has started moves to the end of the list, and is never marked overdue. Move it to **Done** once you have been.

An assistant over MCP can add one too: `create_notebook_task` with `list_id` `bl_conferences`, the first day as `due_date`, and a first line `Location: City, Country` in the notes.

## Professors to talk to

**Professors** is your list of professors to talk to, each with where they work. Type a name in **Add a professor** (or click **New Professor**), then open the card to fill in the **Location** and the notes: the companies they founded or advise, their patents, and how you could license or buy their technology. Links in the notes open from the card, and this list shows a card's notes whole. Search finds a city, so you can see who is where before a trip.

A due date is the day to be in touch by, and **Reached Out** works as it does on Reach Out: it logs today in the notes and sets when to follow up.

An assistant over MCP can add one too: `create_notebook_task` with `list_id` `bl_professors` and a first line `Location: University, City` in the notes.

## On iPhone and iPad

Open **Space → Board**. Tap a column name on a narrow screen or use the side-by-side columns when there is room. Tap **+** to add a card, tap a card to see its notes and links, and use **Edit** to change its text or due date. Touch and hold a card to move it, reorder it, or delete it. The Board's **⋯** menu adds a list.

Cards, lists, due dates, completion and links sync with your Mac. The Mac also offers calendar sessions and **Chat About This**.

## Over MCP and on the web

The Board is one notebook named **Board**, and its cards are that notebook's tasks. An assistant connected over MCP reads and changes them with `list_notebook_tasks`, `create_notebook_task` and `update_notebook_task`, leaving out `notebook_id` to list or add the Board's cards (or passing the Board's `notebook_id` from `list_notebooks`). A chat in ForeverLM, including the chat on a book or paper, can add a card the same way when you ask it to put something on your board; give a card `due_date` to put it on a day. The same cards appear in that notebook's **Tasks** section in the [Web Library](/web-library). The Board is synced like any notebook, so it is the same on your other devices. It is not shared with a team: a team keeps its tasks on its own notebooks (see [Teams](/teams)).
