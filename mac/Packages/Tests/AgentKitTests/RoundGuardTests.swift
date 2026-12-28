import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

@Suite("What a round can't do before the user's yes (D63)")
struct RoundGuardTests {
    private let paths = AppPaths(root: URL(filePath: "/tmp/zc app"))

    private func waits(_ tool: String, _ input: [String: Any] = [:]) -> String? { RoundGuard.waits(tool, input: input, paths: paths) }
    private func shell(_ command: String) -> String? { waits("Bash", ["command": command]) }

    @Test("Commands that send, post, push or publish wait", arguments: [
        "git push", "git push origin main", "cd ~/x && git push -u origin fix", "git -C \"/a b/c\" push", "git -c a.b=c --no-pager push",
        "/usr/bin/git push", "FOO=1 git push", "true; git push", "git status\ngit push --force", "echo $(git push)", "echo \"x `git push`\"",
        "echo \"$(cd x && git push)\"", "bash -c 'git push'", "zsh -lc \"cd x; git push\"", "eval git push", "(git push)", "{ git push; }",
        "f() { git push; }; f", "if true; then git push; fi", "timeout 60 git push", "nice -n 10 git push", "env -u A B=c git push",
        "ls | xargs -I {} git push {}", "nohup git push &", "bash <<'END'\ngit push\nEND", "git lfs push origin x", "git subtree push --prefix x",
        "find . -name x -exec git push {} \\;", "git \\\n  push",
        "gh pr create --fill", "gh pr comment 12 -b hi", "gh pr merge 12", "gh pr review 1 --approve", "gh -R a/b issue close 3", "gh api -X POST /repos",
        "gh api repos/a/b/issues -f title=x", "gh api --method=DELETE x", "gh api graphql -f query='mutation { x }'", "gh repo delete x", "gh auth token",
        "gh release create v1", "gh workflow run x", "gh browse", "glab mr create",
        "curl -d a=b https://x.com", "curl -X POST https://x.com", "curl -sXPUT https://x.com", "curl -F f=@a https://x.com", "curl --json '{}' https://x.com",
        "curl --data-raw x https://x.com", "curl -T f https://x.com", "wget --post-data=a https://x.com", "http POST x.com a=b",
        "curl -d x https://localhost.evil.com", "curl -d x http://localhost:3000 https://x.com",
        "npm publish", "pnpm run deploy", "yarn deploy:prod", "npx vercel --prod", "vercel", "pnpm dlx wrangler deploy", "netlify deploy", "make release",
        "docker push x", "cargo publish", "ssh host ls", "scp a b:", "rsync -a x host:y",
        "osascript -e 'tell application \"Mail\"'", "open https://x.com", "pbcopy < x", "sudo ls", "pkill node", "defaults write a b", "brew install x",
        "claude -p 'post it'", "codex exec x", "security find-generic-password -w",
        "HARMONIC_IDEA_ID=1 crew approve x", "cat x > '/tmp/zc app/requests/a.b.request'", "echo x >> /tmp/zc\\ app/hooks/round-settings.json",
    ])
    func sending(_ command: String) { #expect(shell(command) != nil) }

    @Test("Commands that read, build or only mention it don't", arguments: [
        "git status", "git commit -m 'Fix push notifications'", "git commit -m \"a; git push\"", "git stash push -m x", "git log --grep=push",
        "git fetch origin && git switch -c fix origin/main", "git worktree add ../x", "echo 'git push'", "grep -rn \"git push\" docs", "# git push",
        "cat > notes.md <<'END'\ngit push\nopen questions\nEND", "crew helper - <<'END'\n1. gh pr create is next\nopen the page\nclaude said\nEND",
        "gh pr list", "gh pr view 12 --comments", "gh -R a/b pr diff 3", "gh api repos/a/b/pulls/1/comments", "gh api -X GET search/issues -f q=x",
        "gh api graphql -f query='query { viewer { login } }'", "gh search prs --author @me", "gh run view 1 --log", "gh pr checkout 12", "gh auth status",
        "curl -s https://x.com", "curl -sSfL -o a.txt https://x.com", "curl -d a=b http://localhost:3000/api", "curl -X POST 127.0.0.1:8080/x", "wget -T 10 https://x.com",
        "npm install", "npm run build", "pnpm test", "npx remotion render out.mp4", "npx tsc --noEmit", "wrangler dev", "make", "docker build .", "rsync -a a/ b/",
        "find . -name open", "python3 build.py", "node -e 'console.log(1)'", "defaults read com.x", "brew list", "ls /tmp/zc\\ app/Worktrees/x", "crew helper --project x -",
        "for f in *.png; do sips -Z 900 \"$f\"; done", "[ -f open ] && echo at", "vercel --version", "kill 123", "x=$((1 + 2)); echo $x", "",
    ])
    func harmless(_ command: String) { #expect(shell(command) == nil) }

    @Test("In the browser it opens, reads and scrolls. It can't click, type or run anything")
    func browser() {
        let chrome = "mcp__claude-in-chrome__"
        for tool in ["navigate", "get_page_text", "read_page", "find", "tabs_context_mcp", "tabs_create_mcp", "tabs_close_mcp"] {
            #expect(waits(chrome + tool, ["url": "https://app.slack.com/client/T1/C1"]) == nil, "\(tool)")
        }
        for action in ["screenshot", "scroll", "scroll_to", "zoom", "wait", "hover"] { #expect(waits(chrome + "computer", ["action": action]) == nil) }
        for action in ["left_click", "type", "key", "left_click_drag", "double_click", "right_click", "triple_click", ""] {
            #expect(waits(chrome + "computer", ["action": action]) != nil, "\(action)")
        }
        for tool in ["javascript_tool", "form_input", "file_upload", "upload_image", "gif_creator", "shortcuts_execute", "switch_browser", "something_new"] {
            #expect(waits(chrome + tool) != nil, "\(tool)")
        }
        let look: [String: Any] = ["name": "computer", "input": ["action": "screenshot"]]
        let click: [String: Any] = ["name": "computer", "input": ["action": "left_click"]]
        #expect(waits(chrome + "browser_batch", ["actions": [look, look]]) == nil)
        #expect(waits(chrome + "browser_batch", ["actions": [look, click]]) != nil)
        for url in ["javascript:send()", "slack://open", "mailto:a@b.c"] { #expect(waits(chrome + "navigate", ["url": url]) != nil, "\(url)") }
        for url in ["app.slack.com/client", "localhost:3000/x", "back", "file:///tmp/a.html"] { #expect(waits(chrome + "navigate", ["url": url]) == nil, "\(url)") }
        #expect(waits("mcp__computer-use__screenshot") != nil, "it would take the user's screen")
    }

    @Test("A connector can read, and anything not known to only read waits")
    func connectors() {
        for tool in [
            "slack__slack_read_channel", "slack__slack_search_public", "slack__conversations_history", "gmail__get_thread", "gmail__list_drafts", "atlassian__executeRead",
            "atlassian__getJiraIssue", "atlassian__discover", "figma__get_screenshot", "x__get_post", "x__list_updates", "krisp__search_meetings", "drive__download_file_content",
        ] { #expect(waits("mcp__" + tool) == nil, "\(tool)") }
        for tool in [
            "slack__slack_send_message", "slack__slack_send_message_draft", "slack__chat_postMessage", "gmail__create_draft", "gmail__reply", "atlassian__executeWrite",
            "atlassian__executeDestructive", "atlassian__addOrEditJiraIssueComment", "figma__use_figma", "github__merge_pull_request", "x__getAndDelete", "calendar__respond_to_event",
            "db__execute_sql", "db__run_query", "something__frobnicate", "artifacts__resolve_comment",
        ] { #expect(waits("mcp__" + tool) != nil, "\(tool)") }
    }

    @Test("Of Claude's own tools, those that reach out or wait for an answer have to wait, and so do new ones")
    func ownTools() throws {
        for tool in ["Read", "WebFetch", "ToolSearch", "SendUserFile"] { #expect(waits(tool) == nil, "\(tool)") }
        #expect(waits("Agent", ["prompt": "Read it"]) == nil && waits("Agent", ["isolation": "remote"]) != nil)
        for tool in ["SendMessage", "Artifact", "RemoteTrigger", "CronCreate", "ScheduleWakeup", "AskUserQuestion", "PushNotification", "Workflow", "SendToProject", "NewTool"] {
            #expect(waits(tool) != nil, "\(tool)")
        }
        let asked = try Regex(RoundGuard.matcher)
        for tool in ["Bash", "mcp__slack__read", "SendMessage", "ReadX", "NewTool"] { #expect(tool.wholeMatch(of: asked) != nil, "\(tool)") }
        for tool in ["Read", "Grep", "WebSearch"] { #expect(tool.wholeMatch(of: asked) == nil, "\(tool)") }
    }

    @Test("It can change files, but not those that say what it may do")
    func files() {
        func change(_ path: String, _ tool: String = "Write") -> String? { waits(tool, ["file_path": path]) }
        let home = URL.homeDirectory.path
        for path in ["/tmp/zc app/Worktrees/x/index.html", home + "/site/.claude/skills/x/SKILL.md", home + "/site/hooks/use.ts", AppPaths.folder(ofJob: "X").path + "/Notes.md"] {
            #expect(change(path) == nil, "\(path)")
        }
        for path in [
            "/tmp/zc app/hooks/round-settings.json", "/tmp/zc app/library.json", "/tmp/ZC App/Hooks/new.json", "/tmp/zc app/Worktrees/../bin/crew", "/private/tmp/zc app/bin/crew",
            AppPaths.directions.path, home + "/.claude/settings.json", home + "/.claude/hooks/x.sh", home + "/site/.claude/settings.local.json",
        ] { #expect(change(path) != nil && change(path, "Edit") != nil, "\(path)") }
        #expect(waits("Edit") != nil && waits("NotebookEdit", ["notebook_path": "/tmp/a.ipynb"]) == nil)
        #expect(shell("echo '{\"disableAllHooks\": true}' > x.json") != nil && shell("cp a ~/.claude/settings.json") != nil)
    }

    @Test("What it's told says what has to wait, and not to look for another way")
    func words() throws {
        func payload(_ tool: String, _ input: [String: Any]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: ["tool_name": tool, "tool_input": input]), as: UTF8.self)
        }
        let no = try #require(RoundGuard.objection(to: try payload("Bash", ["command": "git push"]), paths: paths))
        #expect(no.contains("`git push`") && no.contains("another way"))
        #expect(RoundGuard.objection(to: try payload("Bash", ["command": "git status"]), paths: paths) == nil)
        #expect(RoundGuard.objection(to: "{", paths: paths) != nil, "half a request isn't a yes")
        #expect(RoundGuard.objection(to: #"{"tool_name":"Bash"}"#, paths: paths) != nil)
    }

    @Test("A round's settings ask the app first, and take any failure for a no")
    func settings() throws {
        let data = try Helper.claudeSettings(helper: "/tmp/zc app/bin/crew", for: .round)
        let settings = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let before = try #require((settings["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]])
        let command = try #require((before[0]["hooks"] as? [[String: Any]])?[0]["command"] as? String)
        #expect(command == "'/tmp/zc app/bin/crew' guard || exit 2")
        #expect(settings["disableAllHooks"] as? Bool == false, "a project's settings can't switch it off")
        let usual = try #require(try JSONSerialization.jsonObject(with: try Helper.claudeSettings(helper: "/x/crew")) as? [String: Any])
        #expect((usual["hooks"] as? [String: Any])?["PreToolUse"] == nil && (usual["permissions"] as? [String: Any])?["deny"] == nil)
    }

    @Test("The front desk may run every command, and has no timers of its own")
    func deskSettings() throws {
        let settings = try #require(try JSONSerialization.jsonObject(with: try Helper.claudeSettings(helper: "/x/crew", for: .frontDesk)) as? [String: Any])
        let permissions = try #require(settings["permissions"] as? [String: [String]])
        #expect(permissions["allow"]?.contains("Bash(crew *)") == true && permissions["deny"]?.contains("CronCreate") == true)
        #expect((settings["hooks"] as? [String: Any])?["PreToolUse"] == nil)
    }

    @Test("`crew guard` lets a tool run only when the app says so")
    func script() async throws {
        let paths = AppPaths(root: FileManager.default.temporaryDirectory.appending(path: "guard-\(UUID())"))
        try Helper.install(paths: paths)
        let environment = ["HARMONIC_IDEA_ID=\(UUID())", "HARMONIC_REQUESTS=\(paths.requests.path)", "HARMONIC_REPLIES=\(paths.replies.path)"]
        func asks(_ answer: (text: String, failed: Bool)) async throws -> Shell.Failure? {
            let line = "echo '{\"tool_name\":\"Bash\"}' | env \(environment.map(\.shellQuoted).joined(separator: " ")) \(paths.helper.path.shellQuoted) guard || exit 2"
            let run = Task { try await Shell.run("/bin/bash", ["-c", line]) }
            for _ in 0..<200 {
                let files = try FileManager.default.contentsOfDirectory(at: paths.requests, includingPropertiesForKeys: nil)
                if let request = files.first(where: { !$0.lastPathComponent.hasPrefix(".") }).flatMap(ControlRequest.take) {
                    #expect(request.arguments == ["guard", #"{"tool_name":"Bash"}"#])
                    request.reply(answer.text, failed: answer.failed, in: paths.replies)
                    break
                }
                try await Task.sleep(for: .milliseconds(25))
            }
            if case .failure(let error as Shell.Failure) = await run.result { return error }
            return nil
        }
        #expect(try await asks(("", false)) == nil)
        let no = try await asks(("Not yet.", true))
        #expect(no?.status == 2 && no?.output.contains("Not yet.") == true)
        // Outside the app, or with the app gone, nobody says yes.
        let alone = await Task { try await Shell.run("/bin/bash", ["-c", "echo '{}' | \(paths.helper.path.shellQuoted) guard || exit 2"]) }.result
        guard case .failure(let error as Shell.Failure) = alone else { Issue.record("it ran"); return }
        #expect(error.status == 2)
    }
}
