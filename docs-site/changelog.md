# Changelog

All notable changes to ForeverLM are documented here. Dates are in YYYY-MM-DD format.

ForeverLM follows [semantic versioning](https://semver.org) against its public surface: the MCP tool contracts, the knowledge-base/sync format, and licensing compatibility. While the version is 0.x, minor releases may include breaking changes to that surface; patch releases never do.

## Unreleased

- **A crash while syncing is fixed, on the Mac, iPhone and iPad.** When iCloud asked ForeverLM to slow down, the app could quit by itself a moment later, as it sent the changes that had been waiting. It now sends them without quitting.
- **Claude no longer imports whole chats into ForeverLM.** Anthropic's directory does not list connectors that extract chat history, so the tool is gone from Claude; other assistants keep it. A review you hold in Claude through ForeverLM is still saved. Claude also asks before it deletes a Goal.
