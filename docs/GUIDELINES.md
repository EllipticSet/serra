# Development guidelines

Serra is developed with AI, through Bitrig, under the instructions and supervision of its author. These are the instructions and rules the work follows. They are a summary, not a transcript of the conversations.

## Who does what

- **The author** decides what Serra does and how it looks, tests it on an iPhone and a real TV, and is the only one who commits, opens pull requests, merges and answers issues.
- **Bitrig** writes the code, following the author's instructions.
- **AI review**: every change is compared with its description before it is committed, and Codex reviews every pull request. The author decides what to do about each finding, and Bitrig makes the fixes.

## The app

- Use Apple's own solutions: Swift, SwiftUI and system controls, with no third-party dependencies.
- Keep the interface essential and the wording simple.
- Talk only to the TV, on the local network: no account, no cloud, no data collection. The one exception is asking GitHub for Serra’s latest release, only if the user turns it on or asks for it.
- On iPhone Duo, follow Apple’s [guidelines](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo): the same controls in every pose, system bars where the system puts them, and nothing to tap in the fold. The one exception is the author’s choice: fully open and wider than tall, the tabs are in a column on the left.
- Keep tokens and sign-in keys in the keychain. Never save the dashboard's password or the PIN of locked channels.
- Ask before doing something that is hard to undo, in a centered alert with a **Cancel** button.
- Avoid accidental removals: a TV is removed from its own page, not with a swipe.
- Show only what the TV reports, and follow Glasshouse's documented API.
- Never act on the wrong TV: a page starts afresh when another TV is chosen.
- Write the interface in English first, and keep the Italian draft in `Localization/it.json` up to date.
- Keep the demo TV working, so that the app can be tried without a real one.

## Before a commit

- The code does what its description and the changelog say.
- New text has its Italian translation in the draft.
- Alerts have a **Cancel** button.
- There are no secrets, tokens or personal data in the files.
- What can only be checked by hand is listed, then tried on an iPhone and a TV.

## Branches and versions

- Nothing is committed directly to `main`: every change goes through a pull request, closed with squash and merge.
- Branches are named `feature/vX.Y.Z` for versions and `ci/<name>` for workflows.
- Every version updates `MARKETING_VERSION`, in both the app and the widget, and adds a `## X.Y.Z` section to `CHANGELOG.md`, which becomes the release notes.
- A pull request is merged only when no review finding is left open.
- Commits, pull requests, the changelog and answers to issues are in English.
- An issue gets an answer only once the release with its fix is out. It is closed when the fix is certain, or when whoever reported it confirms.
