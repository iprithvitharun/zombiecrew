# ZombieCrew

A Mac app that runs a crew of coding agents side by side. Each session is a live terminal running Claude Code or Codex, in your project or a copy of it, and you see them all at once.

- **A grid of live terminals**, built on Ghostty's terminal engine ([libghostty](https://github.com/iprithvitharun/libghostty-spm)).
- **Sessions work in the real folder**, like a terminal tab, so Claude conversations move freely between ZombieCrew and Ghostty or Terminal. A second session in the same project gets its own copy (a git worktree, or an APFS clone for any other folder), so agents never trip over each other.
- **⌘K brings in Claude conversations** started in any terminal, and resumes them in their folder.
- **⌘T** starts a session. **⌘J** jumps to the next one that needs you.
- **Search** (⌘K) finds any session, open or closed, by its name or what you last asked.
- **Remote Control** per session, so you can check on an agent from your phone.
- **Pinned board**: pin sessions from any project into one view.

## Requirements

- macOS 26 or later
- [Claude Code](https://docs.claude.com/en/docs/claude-code) or [Codex](https://github.com/openai/codex) installed and signed in

## Build from source

```sh
brew install xcodegen
cd mac
xcodegen                 # generates ZombieCrew.xcodeproj from project.yml
open ZombieCrew.xcodeproj
```

Build and run the **ZombieCrew** scheme. Package tests run with `cd mac/Packages && swift test`.

Local builds sign with the maintainer's Developer ID (see `mac/project.yml`). To build on your own Mac, set `CODE_SIGN_IDENTITY` to `-` (ad hoc) or to your own identity and `DEVELOPMENT_TEAM` to your team.

## How it's organised

| Folder | What's in it |
|---|---|
| `mac/App` | The app: scenes, views and the model that ties them together |
| `mac/Packages` | `HarmonicCore` (models, paths), `AgentKit` (agents and terminals), `Workspace` (worktrees and clones), `HarmonicDesign` (design system) |
| `mac/Config` | The name, bundle id, update feed and analytics key, in one file (`Brand.xcconfig`) |
| `mac/scripts/release.sh` | Build, sign, notarize, publish the update and the website, and make the GitHub release |
| `mac/scripts/make-icon.swift` | Draws the app icon (`mac/App/Resources/AppIcon.icon`) and the website's icon |
| `site` | The website; `mac/scripts/deploy-site.sh` builds it with `CHANGELOG.md` and publishes it |
| `CHANGELOG.md` | Every release, for the website and the GitHub releases |
| `docs` | Architecture, design system, decisions (D1 onwards) and the devlog |

The modules still carry the project's working name, Harmonic.

## Updates

Installed copies check `https://updates.zombiecrew.app/latest.json` and install a newer version when you quit. They only accept a download signed by the same Developer ID team.
