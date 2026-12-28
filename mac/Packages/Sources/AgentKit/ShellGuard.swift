import Foundation

/// Judges what a script for the shell would do (D63). A program has to be known to stay on this Mac, because a
/// list of those that send would always miss some. The project's own scripts are read before they run.
struct ShellGuard {
    /// Why something waits, in a few words.
    struct Reason {
        let what: String
        /// Nobody knows that it sends anything. A project's own scripts can do this, and use tools of their own.
        var isMild = false

        init(_ what: String, isMild: Bool = false) { (self.what, self.isMild) = (what, isMild) }
    }

    /// Where its commands may be running: the folder it begins in, and those it goes to.
    private var folders: [URL]
    /// What it writes itself, before it's there to be read.
    private var files: [String: String] = [:]
    private var functions: Set<String> = []
    /// How many scripts deep this one is.
    private var depth = 0
    /// Files a round can't change.
    private let isOffLimits: (String) -> Bool
    /// What no script or code of a round may have in it, in a few words.
    private let oversteps: (String) -> String?

    init(folder: String?, isOffLimits: @escaping (String) -> Bool = { _ in false }, oversteps: @escaping (String) -> String? = { _ in nil }) {
        folders = folder.map { [URL(filePath: $0, directoryHint: .isDirectory)] } ?? []
        (self.isOffLimits, self.oversteps) = (isOffLimits, oversteps)
    }

    func reason(in script: String) -> Reason? {
        if let what = oversteps(script) { return Reason(what) }
        let commands = ShellCommands(script)
        var here = self
        here.files.merge(commands.files) { $1 }
        here.functions.formUnion(commands.functions)
        for command in commands.found where ["cd", "pushd"].contains(command.first) {
            guard let folder = command.dropFirst().first(where: { !$0.hasPrefix("-") }) else { continue }
            here.folders += Self.places(folder, from: here.folders).filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        }
        if let file = (commands.written + commands.found.flatMap(Self.changed)).first(where: here.isLocked) {
            return Reason("changing `\((file as NSString).lastPathComponent)`")
        }
        var mild: Reason?
        let reasons = commands.found.lazy.map(here.reason(for:)) + commands.code.lazy.map(here.reason(inCode:))
        for reason in reasons {
            guard let reason else { continue }
            guard reason.isMild else { return reason }
            mild = mild ?? reason
        }
        if commands.runsUnseen { return Reason("a script from another command, which can't be read first,") }
        if commands.isTooDeep { return Reason("a command this tangled") }
        return mild
    }

    /// A script of the project's own.
    private func reason(inOwn script: String, at folder: URL? = nil) -> Reason? {
        guard depth < 5 else { return nil }
        var inner = self
        inner.depth += 1
        if let folder { inner.folders.insert(folder, at: 0) }
        return inner.reason(in: script).flatMap { $0.isMild ? nil : $0 }
    }

    // MARK: Before the program

    /// Words that come before the command they run, with those of their options that take a value.
    private static let wrappers: [String: Set<String>] = [
        "coproc": [], "nohup": [], "command": [], "builtin": [], "exec": ["-a"], "noglob": [], "env": ["-u", "-C", "-P"], "nice": ["-n"], "timeout": ["-s", "-k"], "gtimeout": ["-s", "-k"],
        "npx": ["-p", "--package", "-c", "--call"], "bunx": [], "pnpx": [], "uvx": ["--from", "--with", "--python", "-p"], "corepack": [], "arch": ["-e"],
        "xargs": ["-I", "-J", "-n", "-P", "-L", "-R", "-S", "-s", "-d", "-a", "-E"], "xcrun": ["--sdk", "-sdk", "--toolchain"], "caffeinate": ["-t", "-w"],
        "cross-env": [], "dotenv": ["-e", "-c", "-v", "-p"], "watch": ["-n"], "stdbuf": ["-i", "-o", "-e"], "script": [], "flock": ["-w"], "taskpolicy": ["-c", "-d", "-g"],
    ]
    /// Programs with a command that runs another program, such as `uv run`.
    private static let runners: [String: Set<String>] = [
        "npm": ["exec", "x"], "pnpm": ["exec", "dlx"], "yarn": ["exec", "dlx"], "bun": ["x"], "uv": ["run"], "poetry": ["run"], "pipenv": ["run"], "pdm": ["run"],
        "pipx": ["run"], "bundle": ["exec"], "mise": ["exec", "x"], "doppler": ["run"], "op": ["run"], "dotenvx": ["run"], "conda": ["run"], "direnv": ["exec"],
        "nvm": ["exec"], "fnm": ["exec"], "rbenv": ["exec"], "pyenv": ["exec"],
    ]
    /// After these comes a file or folder, and then the command.
    private static let withPlace: Set<String> = ["script", "flock", "direnv"]
    /// Options that take a value, so it isn't mistaken for the word that says what to do.
    private static let valued: [String: Set<String>] = [
        "npm": ["--prefix", "-C", "-w", "--workspace", "-p", "--package", "--registry", "--tag", "--otp", "--loglevel"],
        "pnpm": ["--filter", "-F", "-C", "--dir", "--package", "--registry"], "yarn": ["--cwd", "--registry"], "bun": ["--cwd", "--filter", "-F", "--env-file"],
        "uv": ["--with", "--python", "-p", "--extra", "--group", "--env-file", "--directory", "--project", "--package"], "poetry": ["-C", "--directory", "-P", "--project"],
        "git": ["-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"], "gh": ["-R", "--repo"], "glab": ["-R", "--repo"], "conda": ["-n", "-p"],
        "swift": ["-c", "--configuration", "--package-path", "--scratch-path", "--build-path", "--arch", "--triple", "-j"], "make": ["-C", "-f", "-I", "-j"],
        "cargo": ["-p", "--package", "--features", "--profile", "--manifest-path", "--target", "--target-dir", "-j"], "docker": ["--context", "-c", "-H", "--host", "--config", "-l"],
        "xcodebuild": ["-scheme", "-project", "-workspace", "-configuration", "-destination", "-sdk", "-derivedDataPath", "-target", "-archivePath", "-exportPath"],
    ]

    /// Where the word is that says what a program does: `run` in `npm --prefix site run deploy`.
    private static func verb(of program: String, in words: ArraySlice<String>) -> Int? {
        var at = words.startIndex
        while at < words.endIndex, words[at].hasPrefix("-") { at += valued[program]?.contains(words[at]) == true ? 2 : 1 }
        return at < words.endIndex ? at : nil
    }

    /// All its words but the options, as far as it's known which of them take a value. What comes after `--` is for
    /// whatever the program runs.
    private static func words(of program: String, in arguments: [String]) -> [String] {
        var rest = arguments.prefix { $0 != "--" }
        var words: [String] = []
        while let at = verb(of: program, in: rest) {
            words.append(rest[at])
            rest = rest[(at + 1)...]
        }
        return words
    }

    func reason(for command: [String]) -> Reason? {
        var words = command[...]
        var settings: [String: String] = [:]
        /// Drops options, settings and lengths of time up to the command itself.
        func skipAside(_ valued: Set<String>, isPlaced: Bool) {
            while let next = words.first, next.contains(/^([A-Za-z_]\w*=|-|\d+(\.\d+)?[smhd]?$|\{\}$)/) {
                if let match = next.prefixMatch(of: /([A-Za-z_]\w*)=/) { settings[String(match.output.1)] = String(next[match.range.upperBound...]) }
                words = words.dropFirst(valued.contains(next) ? 2 : 1)
            }
            if isPlaced { words = words.dropFirst() }
        }
        while let first = words.first {
            let name = ShellCommands.name(of: first)
            if first.prefixMatch(of: /[A-Za-z_]\w*\+?=/) != nil {
                skipAside([], isPlaced: false)
                if words.first == first { words = words.dropFirst() }
            } else if name == "function" {
                words = words.dropFirst(2)
            } else if ShellCommands.keywords.contains(name) {
                words = words.dropFirst()
                skipAside([], isPlaced: false)
            } else if name == "command", let next = words.dropFirst().first, ["-v", "-V"].contains(next) {
                return nil
            } else if let valued = Self.wrappers[name] {
                words = words.dropFirst()
                skipAside(valued, isPlaced: Self.withPlace.contains(name))
            } else if let runs = Self.runners[name], let at = Self.verb(of: name, in: words.dropFirst()), runs.contains(words[at]) {
                guard let start = Self.verb(of: name, in: words[(at + 1)...]) else { return nil }
                words = words[start...]
                skipAside([], isPlaced: Self.withPlace.contains(name))
            } else {
                break
            }
        }
        return words.first.flatMap { reason(program: $0, Array(words.dropFirst()), settings) }
    }

    /// What a function or script of its own is given can be a command for it to run.
    private func passedOn(_ arguments: [String]) -> Reason? {
        guard depth < 5, arguments.first?.hasPrefix("-") == false else { return nil }
        var inner = self
        inner.depth += 1
        return inner.reason(for: arguments).flatMap { $0.isMild ? nil : $0 }
    }

    // MARK: The program

    private func reason(program: String, _ arguments: [String], _ settings: [String: String]) -> Reason? {
        let name = ShellCommands.name(of: program)
        // `run() { "$@"; }` runs what it's given.
        guard !functions.contains(program) else { return passedOn(arguments) }
        if program.contains(/^\$\{?[@*\d]/) { return nil }
        if isOwn(program), !["gradlew", "mvnw"].contains(name), !ShellCommands.interpreters.contains(name) {
            return reason(other: program, name, arguments, Self.words(of: name, in: arguments))
        }
        if let flags = Self.running[name] {
            return arguments.indices.lazy.filter { flags.contains(arguments[$0]) }.compactMap { reason(for: Array(arguments[($0 + 1)...])) }.first
        }
        // Only Claude's hooks say what happens in a session. From anything else it's made up.
        if ["crew", "harmonic"].contains(name), ["hook", "guard"].contains(arguments.first) { return Reason("speaking for the user") }
        guard !Self.local.contains(name) else { return nil }

        let words = Self.words(of: name, in: arguments)
        let asWritten = Reason("`\(([name] + words.prefix(2)).joined(separator: " ").prefix(60))`")
        if Self.remote.contains(name) {
            // Whether a port on this Mac is open.
            return name == "nc" && words.first.map { Self.isLocal($0) } == true ? nil : Reason("`\(name)`")
        }
        // Asked how it works, or which one it is, it does nothing.
        if arguments.prefix(while: { $0 != "--" }).contains("--help") || (arguments.count == 1 && ["--version", "-V", "-v", "version", "-h", "help"].contains(arguments[0])) { return nil }

        switch name {
        case "git": return reason(git: arguments)
        case "gh", "glab": return reason(host: name, arguments)
        case "curl", "wget", "http", "https", "xh": return Self.isUpload(name, arguments) ? Reason("sending data with `\(name)`") : nil
        case "npm", "pnpm", "yarn", "bun", "deno": return reason(packages: name, arguments)
        case "npm-run-all", "run-s", "run-p": return words.lazy.compactMap { reason(script: $0, of: arguments) }.first
        case "docker", "podman", "nerdctl":
            let before = arguments.prefix(Self.verb(of: "docker", in: arguments[...]) ?? 0)
            let isFar = settings["DOCKER_HOST"] != nil || before.contains { $0.contains(/^(--context|--host|-c|-H)/) }
            let sends = arguments.contains { $0.hasPrefix("--push") || $0.contains(/type=registry|push=true/) } || words.prefix(3).contains { ["push", "login", "publish"].contains($0) }
                || ["stack", "service", "swarm", "trust"].contains(words.first)
            if isFar || sends { return asWritten }
            // Inside one, a command does what it does anywhere: `docker compose exec app npm run deploy`.
            guard let run = arguments.firstIndex(where: ["run", "exec"].contains) else { return nil }
            return arguments.indices[(run + 1)...].lazy.filter { !arguments[$0].hasPrefix("-") }.compactMap { passedOn(Array(arguments[$0...])) }.first
        case "make", "gmake", "just", "task", "rake", "gradle", "gradlew", "mvn", "mvnw", "ant", "turbo", "nx", "lerna", "grunt", "gulp", "invoke":
            let sends = words.contains { !$0.contains("=") && Self.putsOut($0) } || (name == "lerna" && words.first == "version")
            guard !sends else { return asWritten }
            let targets = words.filter { !$0.contains("=") }.map(Optional.init)
            return (targets.isEmpty ? [nil] : targets).lazy.compactMap { recipe($0, of: name, arguments) }.compactMap { reason(inOwn: $0.text, at: $0.folder) }.first
        case "electron-builder":
            let publish = arguments.firstIndex { $0.contains(/^(-p|--publish)\b/) }.map { arguments[$0].split(separator: "=").dropFirst().first.map(String.init) ?? arguments.dropFirst($0 + 1).first }
            return publish == nil || publish == "never" ? nil : asWritten
        case _ where Self.migrators.contains(name):
            return words.isEmpty || words.prefix(2).contains { !Self.planning.isDisjoint(with: $0.split(separator: ":").map(String.init)) } ? nil : asWritten
        case "swift" where words.first?.hasSuffix(".swift") == true, "go" where words.first == "run" && words.last?.hasSuffix(".go") == true:
            return words.lazy.compactMap(text).compactMap(reason(inCode:)).first
        case "rails" where ["runner", "r"].contains(words.first): return reason(running: "ruby", Array(words.dropFirst()))
        case "sudo", "doas": return passedOn(arguments.drop { $0.hasPrefix("-") }.map(\.self)) ?? Reason("`sudo`, which reaches past this session,", isMild: true)
        case _ where Self.services.contains(name): return Self.isLooking(name, arguments) ? nil : asWritten
        case "rsync": return words.contains { $0.contains(":") } ? Reason("`rsync` to another computer") : nil
        case "psql", "pgcli", "pg_dump", "pg_restore", "mysql", "mysqldump", "mariadb", "mongosh", "mongo", "redis":
            return Self.isElsewhere(name, arguments, words, settings) ? Reason("opening a database on another computer") : nil
        case "ngrok", "cloudflared", "localtunnel", "lt", "tailscale": return Reason("`\(name)`, which opens this Mac to others,")
        // Without a window it's only a way to look at pages.
        case "Google Chrome", "Google Chrome for Testing", "Chromium", "chromium", "chrome", "chrome-headless-shell":
            return name == "chrome-headless-shell" || arguments.contains { $0.hasPrefix("--headless") } ? nil : Reason("opening a browser", isMild: true)
        case "osascript", "automator", "shortcuts": return Reason("`\(name)`, which can use the user's other apps,")
        case _ where Self.agents.contains(name): return Reason("another agent (`crew helper` starts one that keeps to the same rules), which")
        case _ where Self.publishers.contains(name): return Reason("`\(name)`, which publishes,")
        case _ where Self.looks[name] != nil:
            return arguments.first.map { first in Self.looks[name]?.contains { first.hasPrefix($0) } == true } == true
                ? nil : Reason("`\(name)`, which reaches past this session,", isMild: true)
        case _ where ShellCommands.shells.union(ShellCommands.interpreters).union([".", "source"]).contains(name):
            return reason(running: name, arguments)
        default: return reason(other: program, name, arguments, words) ?? (Self.tools.contains(name) ? nil : Reason("`\(name)`, which isn't known to stay on this Mac,", isMild: true))
        }
    }

    /// The project's own programs, and those that only send when they're told to.
    private func reason(other program: String, _ name: String, _ arguments: [String], _ words: [String]) -> Reason? {
        // `op run -- npm run deploy`
        let inner = arguments.drop { $0 != "--" }.dropFirst()
        if inner.first?.hasPrefix("-") == false, let reason = reason(for: Array(inner)), !reason.isMild { return reason }
        let isTold = arguments.prefix { $0 != "--" }.enumerated().contains { index, option in
            guard let match = option.wholeMatch(of: /--(publish|push|upload|deploy|tunnel|live|share)(=.*)?/) else { return false }
            let value = match.output.2.map { String($0.dropFirst()) } ?? arguments.dropFirst(index + 1).first
            return !["never", "false", "no"].contains(value)
        }
        // What's built or tested can be called anything.
        let isMaking = ["test", "check", "lint", "build"].contains(words.first)
        let says = words.first == "run" ? words.dropFirst().prefix(1) : words.prefix(2)
        if Self.putsOut(name) || isTold || (!isMaking && says.contains(where: Self.putsOut)) { return Reason("`\(([name] + words.prefix(2)).joined(separator: " ").prefix(60))`") }
        guard isOwn(program) else { return nil }
        if let reason = passedOn(arguments) { return reason }
        guard let text = text(of: program) else { return nil }
        let first = text.prefix { !$0.isNewline }
        if first.hasPrefix("#!"), let runs = first.split(whereSeparator: { " /".contains($0) }).last(where: { !$0.hasPrefix("-") }) {
            return ShellCommands.shells.contains(ShellCommands.name(of: String(runs))) ? reason(inOwn: text) : reason(inCode: text)
        }
        let isCode = ShellCommands.isScript(program) && !ShellCommands.shells.contains((program as NSString).pathExtension)
        return isCode ? reason(inCode: text) : reason(inOwn: text)
    }

    /// Whether a program is the project's, or was made here: one with a path that nobody installed.
    private func isOwn(_ program: String) -> Bool {
        guard program.contains("/") || ShellCommands.isScript(program), !program.hasPrefix(ShellCommands.output), !program.hasPrefix("@") else { return false }
        let path = Self.places(program, from: folders).first?.path ?? program
        return !path.contains(/\/(node_modules|site-packages|\.?venv)\/|\.app\/Contents\/|^\/Users\/[^\/]+\/(\.[^\/]+|go)\/(.*\/)?(bin|shims)\//)
            && !["/usr/", "/bin/", "/sbin/", "/opt/", "/System/", "/Library/"].contains { path.hasPrefix($0) }
    }

    /// They change whichever database the project is set to, and that can be anywhere, unless they only plan it.
    private static let migrators: Set<String> = ["prisma", "drizzle-kit", "knex", "typeorm", "sequelize", "alembic", "dbmate", "goose", "flyway", "liquibase"]
    private static let planning: Set<String> = [
        "dev", "generate", "status", "diff", "validate", "format", "studio", "make", "check", "introspect", "pull", "current", "history", "heads", "show", "revision", "init", "new", "create",
    ]

    /// Those that run a command for each file they find, and after which option.
    private static let running: [String: Set<String>] = [
        "find": ["-exec", "-execdir", "-ok", "-okdir"], "fd": ["-x", "-X", "--exec", "--exec-batch"],
    ]

    /// Programs whose words are files, text or numbers, so `grep push` and `cd deploy` mean nothing by them.
    private static let local: Set<String> = [
        // The shell's own.
        "echo", "printf", "print", "cd", "pushd", "popd", "dirs", "export", "local", "declare", "typeset", "readonly", "unset", "read", "set", "shift", "test", "[", "[[", ":",
        "true", "false", "return", "exit", "break", "continue", "wait", "jobs", "fg", "bg", "disown", "trap", "ulimit", "umask", "getopts", "hash", "type", "let", "alias", "unalias",
        "shopt", "setopt", "unsetopt", "autoload", "eval", "mapfile", "readarray", "done", "fi", "esac", "}", "for", "case", "select", "in", "nvm", "fnm", "rbenv", "pyenv",
        // Text.
        "cat", "bat", "head", "tail", "less", "more", "grep", "egrep", "fgrep", "ugrep", "rg", "ag", "sed", "gsed", "awk", "gawk", "tr", "cut", "paste", "sort", "uniq", "comm", "join",
        "column", "fold", "fmt", "nl", "rev", "tac", "wc", "split", "diff", "cmp", "patch", "colordiff", "delta", "tee", "xxd", "od", "hexdump", "strings", "iconv", "jq", "yq", "xmllint",
        "xsltproc", "pandoc", "md5", "md5sum", "shasum", "sha1sum", "sha256sum", "cksum", "base64", "uuidgen", "openssl", "seq", "shuf", "jot", "bc", "expr", "date", "cal", "sleep", "yes",
        // Files.
        "ls", "eza", "tree", "mkdir", "rm", "rmdir", "mv", "cp", "ln", "touch", "chmod", "chown", "chflags", "find", "fd", "mdfind", "mdls", "stat", "file", "du", "df", "basename", "dirname",
        "realpath", "readlink", "pwd", "which", "whereis", "where", "tar", "zip", "unzip", "zipinfo", "gzip", "gunzip", "zcat", "bzip2", "xz", "zstd", "7z", "7zz", "ditto", "xattr", "mktemp",
        "truncate", "install", "sync", "trash", "GetFileInfo", "SetFile",
        // The Mac, and looking at the network.
        "ps", "top", "lsof", "pgrep", "kill", "uname", "sw_vers", "sysctl", "hostname", "whoami", "id", "groups", "uptime", "vm_stat", "iostat", "nettop", "memory_pressure", "netstat", "ifconfig",
        "ipconfig", "route", "ping", "dig", "nslookup", "host", "whois", "traceroute", "printenv", "locale", "tty", "stty", "tput", "clear", "reset", "man", "apropos", "info", "system_profiler",
        "ioreg", "getconf", "log", "renice", "sample", "leaks", "heap", "vmmap", "footprint", "otool", "nm", "lipo", "dyld_info", "dwarfdump", "atos", "codesign", "spctl", "pkgutil", "plutil",
        "PlistBuddy", "sips", "iconutil", "qlmanage", "textutil", "assetutil", "actool", "ibtool", "hdiutil", "mdutil", "fc-list", "fc-match", "fc-scan", "last", "mount", "arp", "lldb", "vtool", "sdef", "lsregister", "lsappinfo", "dscacheutil", "direnv", "crew", "harmonic", "zombie",
        // Pictures, sound, film and paper.
        "ffmpeg", "ffprobe", "sox", "soxi", "lame", "flac", "afinfo", "afconvert", "avconvert", "magick", "convert", "identify", "mogrify", "montage", "composite", "compare", "cwebp", "dwebp", "avifenc", "heif-convert",
        "exiftool", "optipng", "pngquant", "pngcrush", "oxipng", "jpegoptim", "gifsicle", "gifski", "svgo", "rsvg-convert", "resvg", "inkscape", "potrace", "tesseract", "ocrmypdf", "pdftotext",
        "pdftoppm", "pdftocairo", "pdfinfo", "pdfimages", "pdffonts", "pdfunite", "pdfseparate", "qpdf", "gs", "mutool", "weasyprint", "wkhtmltopdf", "soffice", "yt-dlp", "whisper", "whisper-cli", "mlx_whisper", "demucs", "blender", "Blender", "openscad", "PrusaSlicer", "OrcaSlicer", "BambuStudio",
        "freecadcmd", "FreeCADCmd",
        // Compilers and checks.
        "swiftc", "swift-format", "swiftformat", "swiftlint", "xcodegen", "xctrace", "xcode-select", "xcresulttool", "xccov", "stapler", "simctl", "devicectl", "adb", "clang", "clang++", "gcc", "g++",
        "cc", "c++", "ld", "ar", "cmake", "ninja", "meson", "ctags", "gofmt", "rustc", "rustfmt", "javac", "java", "kotlinc", "tsc", "vue-tsc", "esbuild", "eslint", "prettier", "biome", "oxlint", "stylelint",
        "shellcheck", "shfmt", "pytest", "ruff", "black", "isort", "mypy", "pyright", "flake8", "pylint", "jest", "vitest", "mocha", "ava", "playwright", "cypress", "rspec", "rubocop", "sqlite3", "duckdb",
        "tokei", "cloc", "scc", "madge", "knip", "depcheck", "wait-on", "rimraf", "mkdirp", "shx", "patch-package", "stylus", "sass", "tailwindcss", "postcss", "terser", "swc", "babel", "tsup", "rollup",
        "lightningcss", "html-validate", "py_compile", "compileall", "json.tool", "timeit", "cProfile", "zipfile",
    ]

    /// Tools that stay on this Mac, or only fetch, unless a word says otherwise: `cargo publish`.
    private static let tools: Set<String> = [
        "swift", "xcodebuild", "pod", "carthage", "go", "cargo", "rustup", "zig", "dotnet", "mix", "elixir", "stack", "cabal", "flutter", "dart", "gem", "bundle", "rails", "jekyll", "hugo", "pip", "pip3", "uv",
        "poetry", "pipenv", "pdm", "pipx", "hatch", "flit", "twine", "conda", "mamba", "virtualenv", "tox", "nox", "pre-commit", "mkdocs", "sphinx-build", "jupyter", "streamlit", "gradio", "uvicorn",
        "gunicorn", "flask", "django-admin", "celery", "vite", "webpack", "rspack", "rsbuild", "parcel", "next", "nuxt", "astro", "remix", "gatsby", "docusaurus", "vitepress", "storybook", "sb",
        "svelte-kit", "svelte-check", "remotion", "nodemon", "concurrently", "start-server-and-test", "serve", "http-server", "live-server", "json-server", "ncu", "npm-check-updates", "changeset", "husky", "lint-staged",
        "electron", "electron-forge", "tauri", "expo", "react-native", "capacitor", "mise", "asdf", "volta", "pm2", "ollama", "hyperfine", "http.server", "venv", "unittest", "build", "site", "ensurepip",
        "asyncio", "tkinter", "webbrowser",
    ]

    /// They publish even when they don't say so.
    private static let publishers: Set<String> = [
        "np", "semantic-release", "release-it", "bumpp", "gh-pages", "ghp-import", "surge", "altool", "chromatic", "percy", "lhci", "telegram-send", "ntfy", "apprise",
    ]
    private static let agents: Set<String> = [
        "claude", "claude-code", "codex", "gemini", "cursor-agent", "aider", "opencode", "deepseek", "goose", "amp", "copilot", "crush", "qwen", "droid",
    ]
    private static let remote: Set<String> = ["ssh", "mosh", "scp", "sftp", "ftp", "telnet", "nc", "ncat", "socat", "mail", "mailx", "sendmail", "mutt", "msmtp"]
    /// These reach past the session, to the user's screen, sound, other programs or settings, unless they only look,
    /// which their first word says.
    private static let looks: [String: Set<String>] = [
        "open": [], "cliclick": [], "pbcopy": [], "pbpaste": [], "at": [], "su": [], "shutdown": [], "reboot": [], "pkill": [], "killall": [], "security": [], "screencapture": [], "say": [],
        "afplay": [], "launchctl": ["list", "print", "blame"], "crontab": ["-l"], "tmux": ["ls", "list-", "capture-pane", "has-session"], "screen": ["-ls"], "networksetup": ["-get", "-list"], "scutil": ["--"],
        "pmset": ["-g"], "diskutil": ["list", "info"], "tmutil": ["list", "status", "latestbackup"], "defaults": ["read", "find", "domains"], "softwareupdate": ["-l", "--list"], "installer": [],
        "brew": ["--prefix", "--cellar", "--cache", "--repository", "list", "ls", "info", "search", "config", "deps", "uses", "outdated", "doctor", "leaves", "desc"],
    ]

    /// What programs call it when something leaves this Mac.
    private static let sending: Set<String> = ["push", "publish", "unpublish", "deploy", "upload", "submit", "send", "yank"]

    /// Whether a word, or the name of a project's own script or file, says that it puts something out: `publish`,
    /// `pages:deploy`, `scripts/release.sh`, `publishToMavenCentral`. Not its tests or its notes.
    static func putsOut(_ name: String) -> Bool {
        let file = (name as NSString).lastPathComponent as NSString
        let base = ShellCommands.isScript(name) ? file.deletingPathExtension : file as String
        guard !base.contains(/\.(test|spec)$/), !base.contains(" ") else { return false }
        let words = base.replacing(/([a-z\d])([A-Z])/) { "\($0.output.1) \($0.output.2)" }.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.contains("deploy") || words.contains("publish") || words.last.map(sending.contains) == true || publishers.contains(base) { return true }
        return ["release", "ship"].contains(words.first) && (words.count == 1 || !["note", "notes", "log"].contains(words[1]))
    }

    // MARK: Files

    /// Where a path can lead from the folders it may be named in.
    private static func places(_ path: String, from folders: [URL]) -> [URL] {
        let home = URL.homeDirectory.path
        let path = path.replacing(/^(~|\$HOME|\$\{HOME\})(?=\/|$)/, with: { _ in home })
        guard !path.hasPrefix("/") else { return [URL(filePath: path).standardizedFileURL] }
        return folders.map { $0.appending(path: path).standardizedFileURL }
    }

    private func isLocked(_ path: String) -> Bool { Self.places(path, from: folders).contains { isOffLimits($0.path) } }

    /// The files a command changes, going by its words.
    private static func changed(_ command: [String]) -> [String] {
        let words = command.dropFirst().filter { !$0.hasPrefix("-") }
        return switch command.first.map(ShellCommands.name) {
        case "cp", "ln", "ditto", "install", "rsync": words.last.map { [$0] } ?? []
        case "mv", "rm", "tee", "touch", "truncate", "chmod", "trash": Array(words)
        case "sed", "gsed", "perl": command.contains { $0.hasPrefix("-i") } ? Array(words) : []
        default: []
        }
    }

    /// What's in a script, if it's here to be read.
    private func text(of path: String) -> String? {
        if let written = files[path] ?? files[path.replacing(/^\.\//, with: "")] ?? files["./" + path] { return written }
        for file in Self.places(path, from: folders) {
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            return (values.fileSize ?? .max) < Self.longest ? try? String(contentsOf: file, encoding: .utf8) : nil
        }
        return nil
    }

    /// `python3 scripts/deploy.py`, `source env.sh`, or a module as in `python3 -m twine upload`.
    private func reason(running name: String, _ arguments: [String]) -> Reason? {
        let options = arguments.prefix { $0.hasPrefix("-") }
        if name == "python", let module = options.firstIndex(of: "-m") { return reason(for: Array(arguments[(module + 1)...])) }
        // Only checks how it's written.
        if ShellCommands.shells.contains(name) ? options.contains("-n") : options.contains("--check") { return nil }
        // A project's tests are its own business.
        if options.contains("--test") { return nil }
        // Code that comes as text is looked at by itself. Perl can stand in for `timeout`.
        if ShellCommands.shells.contains(name), options.contains(where: ShellCommands.isShellFlag) { return nil }
        if !ShellCommands.shells.contains(name), let flag = ShellCommands.codeFlag(in: arguments[...]) {
            guard arguments.dropFirst(flag + 1).first?.contains(/exec[ (]*@ARGV/) == true else { return nil }
            return reason(for: ["timeout"] + arguments[(flag + 2)...])
        }
        let words = arguments.prefix { $0 != "--" }.filter { !$0.hasPrefix("-") }
        // After `-`, the script comes from what it's given.
        guard !options.contains("-"), let at = words.firstIndex(where: ShellCommands.isScript) ?? words.indices.first else { return nil }
        let file = words[at]
        guard !file.contains(/\.(test|spec)\.\w+$/) else { return nil }
        // `node …/node_modules/netlify-cli/bin/run.js deploy`
        if let package = file.firstMatch(of: /.*\/node_modules\/(?:\.bin\/)?((?:@[^\/]+\/)?[^\/]+)/) { return reason(for: [String(package.output.1)] + words[(at + 1)...]) }
        let isTold = words.indices.contains(at + 1) && Self.sending.contains(words[at + 1])
        if Self.putsOut(file) || isTold { return Reason("`\(name) \(words[at...].prefix(2).joined(separator: " "))`") }
        let isShell = ShellCommands.shells.union([".", "source"]).contains(name)
        // `source <(kubectl completion zsh)` sets the shell up, as `eval` does.
        if file == ShellCommands.output { return ["source", "."].contains(name) ? nil : Reason("a script from another command, which can't be read first,") }
        // The user's own settings for the shell.
        guard !(file as NSString).lastPathComponent.hasPrefix(".") else { return nil }
        if isShell, let reason = passedOn(Array(words[(at + 1)...])) { return reason }
        guard let text = text(of: file) else { return nil }
        return isShell ? reason(inOwn: text) : reason(inCode: text)
    }

    /// npm's commands for the user's account and packages there.
    private static let accounts: Set<String> = ["login", "adduser", "token", "owner", "access", "dist-tag", "deprecate", "team", "org", "hook", "profile", "trust"]

    /// npm and those like it: their own commands, the project's scripts, and with most also any program it uses.
    private func reason(packages name: String, _ arguments: [String]) -> Reason? {
        guard let at = Self.verb(of: name, in: arguments[...]) else { return nil }
        let rest = Array(arguments[(at + 1)...])
        let waits = Reason("`\(name) \(arguments[at...].prefix(2).joined(separator: " "))`")
        let harmless: Set = [
            "install", "i", "add", "ci", "remove", "rm", "uninstall", "un", "update", "up", "upgrade", "outdated", "list", "ls", "ll", "view", "info", "show", "why",
            "explain", "audit", "fund", "pack", "cache", "prune", "dedupe", "doctor", "search", "init", "create", "link", "unlink", "config", "get", "help", "root",
            "prefix", "bin", "import", "rebuild", "whoami", "ping", "query", "store", "fetch", "patch", "pkg", "sbom", "approve-builds", "licenses", "env", "node",
            "fmt", "lint", "check", "compile", "doc", "types", "coverage", "bench", "pm", "install-scripts",
        ]
        switch arguments[at] {
        case "publish": return rest.contains("--dry-run") ? nil : waits
        case "eval": return nil
        case let verb where Self.accounts.contains(verb): return ["ls", "list", "get"].contains(rest.first) ? nil : waits
        // Its own part stays here, but what the project runs after it often doesn't.
        case "version": return reason(script: "version", of: arguments)
        case "run", "run-script", "task":
            guard let script = Self.verb(of: name, in: rest[...]).map({ rest[$0] }) else { return nil }
            if ShellCommands.isScript(script) { return reason(running: name, rest) }
            // Some run any program when no script has that name.
            return reason(script: script, of: arguments) ?? (packageScript(script, of: arguments) == nil ? passedOn(rest) : nil)
        case "start", "test", "stop", "restart": return reason(script: arguments[at], of: arguments)
        case "t": return reason(script: "test", of: arguments)
        case "workspace" where name == "yarn": return reason(packages: name, Array(rest.dropFirst()))
        case "workspaces" where name == "yarn": return rest.contains(where: Self.putsOut) ? waits : nil
        case let file where ShellCommands.isScript(file): return reason(running: name, Array(arguments[at...]))
        case let verb where Self.putsOut(verb): return waits
        case let verb where packageScript(verb, of: arguments) != nil: return reason(script: verb, of: arguments)
        case let verb where harmless.contains(verb) || (name == "bun" && verb == "build"): return nil
        default: return reason(for: Array(arguments[at...]))
        }
    }

    /// One of the project's scripts, by its name and by what it runs.
    private func reason(script name: String, of arguments: [String]) -> Reason? {
        if Self.putsOut(name) { return Reason("`\(name)`, a script of the project's,") }
        return packageScript(name, of: arguments).flatMap { reason(inOwn: $0.text, at: $0.folder) }
    }

    /// What a script in the nearest `package.json` runs, with what runs before and after it.
    private func packageScript(_ name: String, of arguments: [String]) -> Recipe? {
        // After `--` comes more for the script itself.
        let more = arguments.drop { $0 != "--" }.dropFirst().map(\.shellQuoted)
        return nearest(["package.json"], arguments).lazy.compactMap { file in
            let scripts = ((try? JSONSerialization.jsonObject(with: Data(file.text.utf8))) as? [String: Any])?["scripts"] as? [String: String]
            let found = ["pre" + name, name, "post" + name].compactMap { step in scripts?[step].map { step == name ? ([$0] + more).joined(separator: " ") : $0 } }
            return found.isEmpty ? nil : Recipe(text: found.joined(separator: "\n"), folder: file.folder)
        }.first
    }

    /// What a target in the nearest Makefile or justfile runs, after what it needs. Without a name it's the first.
    private func recipe(_ name: String?, of program: String, _ arguments: [String]) -> Recipe? {
        let names = ["make": ["Makefile", "makefile", "GNUmakefile"], "gmake": ["Makefile", "makefile", "GNUmakefile"], "just": ["justfile", "Justfile", ".justfile"]][program] ?? []
        return nearest(names, arguments).lazy.compactMap { file in
            let lines = file.text.split(separator: "\n", omittingEmptySubsequences: false)
            let start = lines.firstIndex { line in
                guard let named = line.prefixMatch(of: /([A-Za-z_@][^:=#]*):(?!=)/)?.output.1.split(whereSeparator: \.isWhitespace) else { return false }
                return name.map { name in named.contains { $0.drop { $0 == "@" } == name } } ?? true
            }
            guard let start else { return nil }
            let needs = lines[start].drop { $0 != ":" }.dropFirst().prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace).map { "\(program) \($0)" }
            let steps = lines[(start + 1)...].prefix { $0.first?.isWhitespace ?? true }.map { String($0.drop { " \t@-".contains($0) }) }
            return Recipe(text: (needs + steps).joined(separator: "\n"), folder: file.folder)
        }.first
    }

    /// Commands from a project's own file, or that whole file, and where it is.
    private struct Recipe {
        let text: String
        let folder: URL
    }

    /// The nearest file of one of these names, from each folder the command may be in upwards.
    private func nearest(_ names: [String], _ arguments: [String]) -> [Recipe] {
        let elsewhere = arguments.firstIndex { ["--prefix", "-C", "--dir", "--cwd"].contains($0) }.flatMap { arguments.dropFirst($0 + 1).first }
        return ((elsewhere.map { Self.places($0, from: folders) } ?? []) + folders).compactMap { folder in
            var place = folder
            for _ in 0..<6 where place.path != "/" {
                for name in names {
                    if let text = try? String(contentsOf: place.appending(path: name), encoding: .utf8) { return Recipe(text: text, folder: place) }
                }
                place.deleteLastPathComponent()
            }
            return nil
        }
    }

    // MARK: Git and its hosts

    private static let gitCommands: Set<String> = [
        "add", "am", "apply", "archive", "bisect", "blame", "branch", "bundle", "cat-file", "check-attr", "check-ignore", "check-ref-format", "checkout", "checkout-index", "cherry", "cherry-pick", "clean",
        "clone", "commit", "commit-graph", "commit-tree", "config", "count-objects", "describe", "diff", "diff-files", "diff-index", "diff-tree", "difftool", "fast-export", "fast-import", "fetch", "filter-branch",
        "filter-repo", "for-each-ref", "format-patch", "fsck", "gc", "grep", "hash-object", "help", "index-pack", "init", "interpret-trailers", "log", "ls-files", "ls-remote", "ls-tree", "mailinfo", "maintenance",
        "merge", "merge-base", "merge-file", "merge-tree", "mergetool", "mktree", "mv", "name-rev", "notes", "pack-objects", "pack-refs", "patch-id", "prune", "pull", "range-diff", "read-tree", "rebase", "reflog",
        "remote", "repack", "replace", "rerere", "reset", "restore", "rev-list", "rev-parse", "revert", "rm", "shortlog", "show", "show-branch", "show-ref", "sparse-checkout", "stage", "stash", "status",
        "stripspace", "submodule", "switch", "symbolic-ref", "tag", "unpack-objects", "update-index", "update-ref", "var", "verify-commit", "verify-tag", "version", "whatchanged", "worktree", "write-tree",
    ]

    private func reason(git arguments: [String]) -> Reason? {
        guard let at = Self.verb(of: "git", in: arguments[...]) else { return nil }
        let rest = Array(arguments[(at + 1)...])
        switch arguments[at] {
        case "push", "send-email", "send-pack", "imap-send": return Reason("`git \(arguments[at])`")
        case "lfs", "subtree": return rest.first == "push" ? Reason("`git \(arguments[at]) push`") : nil
        // These run a command of their own.
        case "submodule" where rest.contains("foreach"): return reason(in: rest.drop { $0 != "foreach" }.dropFirst().joined(separator: " "))
        case "bisect" where rest.first == "run": return reason(for: Array(rest.dropFirst()))
        case "rebase":
            return rest.indices.lazy.compactMap { index in
                ["-x", "--exec"].contains(rest[index]) ? rest.dropFirst(index + 1).first.flatMap { reason(in: $0) } : nil
            }.first
        // For all of the user's projects.
        case "config" where !Set(rest).isDisjoint(with: ["--global", "--system"]) && (rest.contains("--unset") || rest.filter { !$0.hasPrefix("-") }.count > 1):
            return Reason("changing the user's own settings for Git")
        case let verb where Self.gitCommands.contains(verb): return nil
        // An alias of the user's or an add-on, which can do anything.
        default: return Reason("`git \(arguments[at])`, which isn't one of git's own commands,", isMild: true)
        }
    }

    /// GitHub's and GitLab's commands. Anything but looking waits.
    private func reason(host: String, _ arguments: [String]) -> Reason? {
        guard let at = Self.verb(of: host, in: arguments[...]) else { return nil }
        let options = Array(arguments[(at + 1)...])
        let verb = Self.verb(of: host, in: options[...]).map { options[$0] }
        let waits = Reason("`\([host, arguments[at], verb].compactMap(\.self).joined(separator: " "))`")
        switch arguments[at] {
        case "search", "status", "help", "version", "completion", "co": return nil
        case "pr" where verb == "create" && options.contains("--dry-run"): return nil
        // Someone with two accounts names one for a single command this way. `switch` changes it for everything.
        case "auth": return ["status", "token"].contains(verb) ? nil : waits
        case "api":
            for (index, option) in options.enumerated() {
                guard let match = option.wholeMatch(of: /(?:-X|--method)=?(\w*)/) else { continue }
                let method = (match.output.1.isEmpty ? options.dropFirst(index + 1).first ?? "" : String(match.output.1)).uppercased()
                return method == "GET" || Self.isQuery(options) ? nil : Reason("`\(host) api` with \(method)")
            }
            let sends = options.contains { $0.prefixMatch(of: /-[fF]|--(raw-)?field|--input/) != nil }
            return sends && !Self.isQuery(options) ? Reason("sending data with `\(host) api`") : nil
        case "pr", "mr", "issue", "repo", "run", "ci", "workflow", "release", "gist", "snippet", "project", "label", "cache", "config", "alias", "extension", "ruleset", "secret", "variable", "org", "ssh-key", "gpg-key",
            "attestation", "codespace":
            let looks: Set = [
                "view", "list", "ls", "diff", "checks", "check", "status", "clone", "download", "watch", "checkout", "co", "get", "item-list", "field-list", "set-default", "verify", "trace",
            ]
            return verb.map(looks.contains) ?? true ? nil : waits
        default: return waits
        }
    }

    /// Whether GraphQL is only asked something. What it's asked has to be here to be read.
    private static func isQuery(_ options: [String]) -> Bool {
        let asked = options.compactMap { option in
            option.prefixMatch(of: /(?:-[fF]|--(?:raw-)?field=)?query=\s*/).map { option[$0.range.upperBound...] }
        }
        return options.contains("graphql") && !asked.isEmpty && asked.allSatisfy { $0.contains(/^(\{|query|fragment)/) }
            && !options.contains { $0.contains("mutation") || $0.hasPrefix("--input") }
    }

    // MARK: Services

    /// Tools that speak to a service as the user.
    private static let services: Set<String> = [
        "vercel", "vc", "netlify", "wrangler", "firebase", "fly", "flyctl", "heroku", "railway", "render", "eas", "supabase", "gcloud", "gsutil", "aws", "awslocal", "az", "kubectl", "oc", "helm", "terraform",
        "tofu", "pulumi", "doctl", "cdk", "sam", "serverless", "sls", "amplify", "convex", "modal", "kamal", "ansible", "ansible-playbook", "fastlane", "rclone", "s3cmd", "stripe", "twilio", "shopify", "jira",
        "acli", "linear", "slack", "hub", "tea", "lab", "svn", "notarytool", "sentry", "turso", "planetscale", "pscale", "neon", "neonctl", "bq", "hf", "huggingface",
    ]
    private static let looking: Set<String> = [
        "get", "list", "ls", "lsf", "lsd", "lsl", "lsjson", "tree", "size", "describe", "logs", "log", "tail", "show", "view", "status", "whoami", "info", "inspect", "search", "history", "diff", "plan", "preview", "validate",
        "fmt", "output", "explain", "top", "ps", "cat", "version", "help", "dev", "serve", "synth", "template", "lint", "init", "types", "scan", "filter", "head", "pull", "wait", "about", "cluster", "can", "current",
        "emulators", "port", "read", "query", "download",
    ]
    private static let changing: Set<String> = sending.union([
        "create", "add", "update", "edit", "write", "delete", "remove", "post", "reply", "comment", "move", "merge", "set", "replace", "transition", "run", "trigger", "invite", "share", "start", "stop", "approve",
        "rm", "cp", "copy", "copyto", "mv", "moveto", "bisync", "sync", "put", "apply", "destroy", "exec", "up", "down", "scale", "rollback", "restart", "undo", "pause", "resume", "invoke", "import", "login", "logout",
        "promote", "alias", "install", "upgrade", "uninstall", "commit", "ci", "cordon", "uncordon", "drain", "label", "annotate", "taint", "patch", "expose", "autoscale", "reset", "change", "batch", "enable", "disable",
        "attach", "detach", "cancel", "assign", "link", "unlink", "purge", "clean", "clear", "execute", "restore", "release", "reboot", "terminate", "tag", "untag", "register", "accept", "reject", "grant", "revoke",
    ])
    /// Commands of theirs that stay on this Mac, though they sound as if they change something.
    private static let stays: Set<String> = [
        "supabase start", "supabase stop", "supabase gen", "supabase migration new", "vercel build", "vc build", "vercel env pull", "netlify build", "firebase emulators:start", "firebase emulators:exec",
        "sam build", "sam local", "cdk synth", "kubectl config", "gcloud config", "gcloud auth print-access-token", "eas build:list", "sentry login", "supabase db reset", "supabase db diff",
        "stripe listen", "hf cache", "hf env",
    ]

    /// Whether it only looks, like `vercel logs` or `kubectl get pods`: the first word that says decides.
    private static func isLooking(_ service: String, _ arguments: [String]) -> Bool {
        if arguments.contains(where: ["--live", "--linked"].contains) || arguments.contains(where: RoundGuard.changesData) { return false }
        // An emulator.
        if let place = arguments.firstIndex(where: { $0.hasPrefix("--endpoint") }) {
            return isLocal(arguments[place].split(separator: "=", maxSplits: 1).dropFirst().first ?? arguments.dropFirst(place + 1).first.map { $0[...] } ?? "x.com")
        }
        if arguments.contains(where: ["--local", "--dry-run", "--dryrun", "--dry-run=client", "--dry-run=server"].contains) { return true }
        var isValue = false
        // A word after an option can be its value: `dev` in `kubectl -n dev apply`.
        let words = arguments.prefix { $0 != "--" }.filter { !$0.hasPrefix("-") }
        let sure = arguments.prefix { $0 != "--" }.filter { word in
            defer { isValue = word.hasPrefix("-") && !word.contains("=") }
            return !word.hasPrefix("-") && !isValue
        }
        let asWritten = ([service] + sure).joined(separator: " ")
        if stays.contains(where: { asWritten == $0 || asWritten.hasPrefix($0 + " ") }) {
            return !(sure.first == "config" && sure.dropFirst().first.map { changing.contains($0) || $0.hasPrefix("set") } == true)
        }
        // From the service to this Mac.
        let places = sure + (arguments.last == "-" ? ["-"] : [])
        if !Set(sure).isDisjoint(with: ["cp", "copy", "sync", "copyto"]), places.count > 2, let to = places.last, !to.contains(":"), places[places.count - 2].contains(":") { return true }
        // Amazon's and Google's name one of their many services first, and some of those are called `logs`.
        let isLarge = ["aws", "awslocal", "gcloud", "az", "gsutil"].contains(service)
        func verbs(_ word: String) -> [String] {
            // `describe-instances`, Netlify's `getSite` and Heroku's `config:get`.
            if ["heroku", "netlify", "firebase"].contains(service), word.contains(":") { return word.split(separator: ":").reversed().map(String.init) }
            return [String(word.prefix { $0 != "-" && !$0.isUppercase })]
        }
        for word in (isLarge && service != "gsutil" ? sure.dropFirst() : sure[...]).prefix(4) {
            let verbs = verbs(word)
            if verbs.contains(where: changing.contains) { return false }
            guard verbs.contains(where: looking.contains) else { continue }
            // What stood before it can't have been what it's told to do.
            return !words.prefix { $0 != word }.contains(where: changing.contains)
        }
        // Heroku's `config`.
        return service == "heroku" && ["config", "apps", "addons", "releases"].contains(sure.first)
    }

    // MARK: Data

    /// On this Mac. A server here is the round's own.
    static func isLocal(_ address: some StringProtocol) -> Bool {
        String(address).contains(/^(\w+(\+\w+)?:\/\/)?([^@\/]*@)?([\w-]+\.)*(localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\])?(:(\d+|\$\{?\w+\}?|\$\(\)))?([\/?]|$)/)
    }

    /// Whether a database is on another computer, as far as the command says it.
    private static func isElsewhere(_ program: String, _ arguments: [String], _ words: [String], _ settings: [String: String]) -> Bool {
        func isHere(_ host: some StringProtocol) -> Bool { isLocal(host) || host.hasPrefix("/") }
        if settings.contains(where: { $0.key.contains(/HOST|UR[IL]|SERVICE/) && !isHere($0.value) }) { return true }
        for (index, word) in arguments.enumerated() {
            if word.contains("://") || word.contains(/^\$\{?\w*(HOST|UR[IL]|DSN|CONN)/) { return !isLocal(word) }
            if let host = word.firstMatch(of: /\bhost(?:addr)?=(\S*)/) { return !isHere(host.output.1) }
            if word.contains(/\bservice=/) { return true }
            guard let match = word.wholeMatch(of: /(?:-h|--host)=?(.*)/) else { continue }
            return !isHere(match.output.1.isEmpty ? arguments.dropFirst(index + 1).first ?? "" : String(match.output.1))
        }
        // `mongosh db.example.com/x`
        return program.hasPrefix("mongo") && words.first.map { $0.contains(/[.:\/]/) && !isLocal($0) } == true
    }

    /// Code that plainly sends something, or that runs a command which does.
    private func reason(inCode code: String) -> Reason? {
        guard code.utf8.count < Self.longest else { return nil }
        if let what = oversteps(code) { return Reason(what) }
        let request = Self.httpSend.found(in: code) ?? (code.contains("urllib") ? Self.urllibSend.found(in: code) : nil)
        // Names of formats look like addresses.
        let addresses = request == nil ? [] : Self.address.ranges(in: code).map { code[$0] }.filter { !$0.contains(/\/\/(www\.w3\.org|json-schema\.org|schemas\.)/) }
        let isHere = Self.server.isIn(code) || (!addresses.isEmpty && addresses.allSatisfy { Self.isLocal($0) })
        if let sends = Self.sendingCall.found(in: code) ?? (isHere ? nil : request) {
            return Reason("code with `\(sends.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(50))`, which can send something,")
        }
        guard depth < 5 else { return nil }
        var inner = self
        inner.depth += 1
        return Self.commands(in: code).lazy.compactMap { inner.reason(in: $0) }.first { !$0.isMild }
    }

    /// Longer than anyone writes by hand.
    private static let longest = 300_000

    /// Looks through long texts, for which Swift's own regular expressions take seconds.
    private struct Pattern: Sendable {
        private let expression: NSRegularExpression?

        init(_ pattern: String) { expression = try? NSRegularExpression(pattern: pattern) }

        func found(in text: String) -> Substring? {
            expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).flatMap { Range($0.range, in: text) }.map { text[$0] }
        }
        func isIn(_ text: String) -> Bool { found(in: text) != nil }

        func ranges(in text: String) -> [Range<String.Index>] {
            expression?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) } ?? []
        }
    }

    /// Calls that only ever send: mail, and what the libraries of the usual services are called with.
    private static let sendingCall = Pattern(#"smtplib|sendmail|nodemailer|\b(twilio|sendgrid|mailgun)\b|["'](resend|web-push|postmark)["']|sendBeacon\(|/sendMessage\b|chat_postMessage|chat\.postMessage|files_upload|\.create_(comment|issue|pull|tweet|review)\(|\b(issues|pulls|repos)\.create|createComment\(|messages\(\)\s*\.send|\b(bot|client|telegram)\.send_?[mM]essage\(|\.put_object\(|\.upload_file(obj)?\(|PutObjectCommand|\.update_status\("#)
    /// A request that isn't only for reading, in the ways Python and JavaScript write it.
    private static let httpSend = Pattern(#"\b(requests|httpx|session|sess|s|client|c|axios|got|ky|http|needle|superagent|request|agent|api|conn)\.(post|put|patch|delete)\(|(\btype|[mM]ethod)["']?\s*[:=]\s*["'`](?i:post|put|patch|delete)["'`]|Net::HTTP(\.|::)(?i:post|put|patch|delete)|CURLOPT_POST|\b(request|open|fetch|stream)\(\s*["'`](?i:post|put|patch|delete)["'`]|\w\(\s*["'`](POST|PUT|PATCH|DELETE)["'`]\s*,"#)
    /// A server's own requests are for whoever opens it.
    private static let server = Pattern(#"\.listen\(|createServer|HTTPServer|serve_forever|Bun\.serve|Deno\.serve|uvicorn\.run|app\.run\("#)
    private static let urllibSend = Pattern(#"\b(Request|urlopen)\([^\n]*\bdata\s*=|\b(Request|urlopen)\(\s*[^,()\n]+,\s*(?!headers|timeout|context|method)[\w"'{]"#)
    private static let address = Pattern(#"(https?|wss?)://[^\s"'`)<>]+"#)
    /// How code runs other programs.
    private static let runner = Pattern(#"subprocess|os\.system|os\.popen|child_process|Deno\.Command|Bun\.|execa|shelljs|\bzx\b|Open3|\bsystem\b|\bpopen\b"#)
    private static let runs = Pattern(#"\b(run|call|check_call|check_output|Popen|popen|system|exec|execSync|execFile|execFileSync|spawn|spawnSync|Command|execa|execaSync|getoutput|capture2e?|capture3)\("#)
    private static let template = Pattern(#"\$`[^`]*`"#)

    /// The commands that code runs, as far as they're written in it: `subprocess.run(["git", "push"])`, `execSync('npx vercel')`.
    static func commands(in code: String) -> [String] {
        guard runner.isIn(code) else { return [] }
        return template.ranges(in: code).map { String(code[$0].dropFirst(2).dropLast()) } + runs.ranges(in: code).compactMap { command(in: code[$0.upperBound...].prefix(4000)) }
    }

    /// The words of a call, up to its last bracket or its options. What isn't written out is an `x`.
    private static func command(in call: Substring) -> String? {
        var words: [String] = []
        var rest = call
        var open = 0
        var isOther = false
        func end() { if isOther { words.append("x") }; isOther = false }
        while let character = rest.popFirst() {
            switch character {
            case "\"", "'", "`":
                // Python's f"…" and r"…".
                isOther = false
                var text = ""
                while let next = rest.popFirst(), next != character { text.append(next == "\\" ? rest.popFirst() ?? " " : next) }
                words.append(text)
            case "[", "(": open += 1
            case ")" where open == 0, "{", "=":
                if character != "=" { end() }
                return finish()
            case "]", ")":
                end()
                open -= 1
            case ",": end()
            case _ where character.isLetter: isOther = true
            default: break
            }
            guard words.count < 40 else { break }
        }
        return finish()

        func finish() -> String? {
            guard let first = words.first, first != "x" else { return nil }
            // One string is a line for the shell.
            return first.contains(" ") ? first : words.map(\.shellQuoted).joined(separator: " ")
        }
    }

    // MARK: Uploads

    private static let uploading: Set<String> = [
        "-d", "-F", "-T", "--data", "--data-raw", "--data-binary", "--data-ascii", "--data-urlencode", "--form", "--form-string", "--json", "--upload-file",
        "--post-data", "--post-file", "--body-data", "--body-file",
    ]
    /// The other options that take a value, so it isn't mistaken for the address.
    private static let withValue: Set<String> = [
        "-X", "--request", "--method", "-H", "--header", "-o", "--output", "-A", "--user-agent", "-e", "--referer", "-b", "--cookie", "-c", "--cookie-jar",
        "-m", "--max-time", "--connect-timeout", "--retry", "--retry-delay", "-u", "--user", "-w", "--write-out", "-x", "--proxy", "-r", "--range", "-C",
        "--continue-at", "-K", "--config", "--resolve", "--cacert", "--cert", "--key", "--output-dir", "--limit-rate", "--max-redirs", "-O", "-P",
    ]

    private static func isUpload(_ program: String, _ arguments: [String]) -> Bool {
        var words: [String] = []
        var method: String?
        var hasData = false
        var isGet = false
        var rest = arguments[...]
        while let word = rest.popFirst() {
            guard word.hasPrefix("-"), word != "-" else {
                words.append(word)
                continue
            }
            // `-sXPUT` is `-s -X PUT`, and `--method=PUT` is `--method PUT`.
            var option = word
            var value: String?
            if word.hasPrefix("--"), let equals = word.firstIndex(of: "=") {
                (option, value) = (String(word[..<equals]), String(word[word.index(after: equals)...]))
            } else if !word.hasPrefix("--"), program == "curl" {
                let letters = word.dropFirst()
                let end = letters.firstIndex { uploading.contains("-\($0)") || (withValue.contains("-\($0)") && !"OP".contains($0)) }
                isGet = isGet || letters[..<(end ?? letters.endIndex)].contains("G")
                if let end {
                    option = "-\(letters[end])"
                    value = letters.index(after: end) < letters.endIndex ? String(letters[letters.index(after: end)...]) : nil
                }
            } else if program == "wget", word == "-T" {
                // Its time limit.
                option = "-m"
            }
            isGet = isGet || option == "--get"
            guard uploading.contains(option) || withValue.contains(option) else { continue }
            if program == "curl", ["-O", "-P"].contains(option) { continue }
            let given = value ?? rest.popFirst() ?? ""
            if uploading.contains(option) { hasData = true }
            if ["-X", "--request", "--method"].contains(option) { method = given.uppercased() }
        }
        if !["curl", "wget"].contains(program) {
            // HTTPie: `POST example.com name=value`. Two equals signs only add to the address.
            if let first = words.first, first.allSatisfy(\.isUppercase) { method = words.removeFirst() }
            hasData = hasData || words.dropFirst().contains { $0.contains(/^[^=:@]+(:?=|@)(?!=)/) }
            words = Array(words.prefix(1))
        }
        if !words.isEmpty, words.allSatisfy({ isLocal($0) }) { return false }
        // Some do something when they're only opened, as bots and deploy hooks have.
        if words.contains(where: { $0.contains(/(?i)(\/\/([\w-]+\.)*(api|hooks?)\.|\/api\/)[^?#]*\/(send(?!er)\w*|chat\.postMessage|publish|trigger|deploy)([\/?#]|$)/) }) { return true }
        if let method { return !["GET", "HEAD", "OPTIONS"].contains(method) }
        return hasData && !isGet
    }
}
