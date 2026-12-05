import Foundation

enum MCPServer {
    static let argument = "--mcp"
    static let protocolVersion = "2025-06-18"
    static let executable = "/Applications/Scrunny.app/Contents/MacOS/Scrunny"
    static let claudeCommand = "claude mcp add scrunny -- \(executable) --mcp"
    static let configSnippet = """
    {
      "mcpServers": {
        "scrunny": {
          "command": "\(executable)",
          "args": ["--mcp"]
        }
      }
    }
    """
    static let codexSnippet = """
    [mcp_servers.scrunny]
    command = "\(executable)"
    args = ["--mcp"]
    """

    private static let output = NSLock()
    private static let calls = DispatchGroup()

    static func runIfRequested() {
        guard CommandLine.arguments.contains(argument) else { return }
        signal(SIGPIPE, SIG_IGN)
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            handle(Data(line.utf8))
        }
        calls.wait()
        exit(0)
    }

    private static func log(_ message: String) {
        FileHandle.standardError.write(Data("scrunny-mcp: \(message)\n".utf8))
    }

    private static func send(_ message: [String: Any]) {
        var data = JSON.data(message)
        data.append(0x0A)
        output.lock()
        FileHandle.standardOutput.write(data)
        output.unlock()
    }

    private static func reply(_ id: Any, result: Any) {
        send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func reply(_ id: Any, code: Int, message: String) {
        send(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
    }

    private static func handle(_ data: Data) {
        guard let message = JSON.object(data) else {
            reply(NSNull(), code: -32700, message: "Parse error")
            return
        }
        guard let method = message["method"] as? String else { return }
        guard let id = message["id"], !(id is NSNull) else { return }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            reply(id, result: [
                "protocolVersion": protocolVersion,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "scrunny", "title": "Scrunny", "version": version],
                "instructions": instructions
            ])
        case "ping":
            reply(id, result: [String: Any]())
        case "tools/list":
            reply(id, result: ["tools": tools])
        case "tools/call":
            guard let name = params["name"] as? String else {
                reply(id, code: -32602, message: "Missing tool name")
                return
            }
            guard tools.contains(where: { $0["name"] as? String == name }) else {
                reply(id, code: -32602, message: "Unknown tool \(name)")
                return
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            calls.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                reply(id, result: forward(name, arguments: arguments))
                calls.leave()
            }
        default:
            reply(id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private static func forward(_ name: String, arguments: [String: Any]) -> [String: Any] {
        guard let fd = connectToApp() else {
            return AgentTools.failure("Scrunny is not answering. Ask the user to open Scrunny (installed in /Applications) and try again.")
        }
        defer { close(fd) }
        guard AgentSocket.writeLine(fd, JSON.data(["tool": name, "arguments": arguments])),
              let line = AgentSocket.readLine(fd),
              let response = JSON.object(line) else {
            return AgentTools.failure("Scrunny closed the connection before answering")
        }
        return response
    }

    private static func connectToApp() -> Int32? {
        let path = AgentSocket.path
        if let fd = AgentSocket.connect(path) { return fd }
        log("launching Scrunny")
        if !launch(["-g", "-j", "-b", SystemChecks.bundleIdentifier, "--args", AgentServer.launchArgument]) {
            _ = launch(["-g", "-j", "/Applications/Scrunny.app", "--args", AgentServer.launchArgument])
        }
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            usleep(150_000)
            if let fd = AgentSocket.connect(path) { return fd }
        }
        log("socket not ready at \(path)")
        return nil
    }

    private static func launch(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    static let instructions = """
    Scrunny is the user's macOS screenshot app and library. Every screenshot is a package in ~/Pictures/Scrunny, \
    filed in folders (at most 2 levels, like "Safari/GitHub") and shown live in the Scrunny window.

    - Use take_screenshot to see the screen. Prefer target "window" with app (for example "Safari" or "com.apple.Safari") \
    to capture one app; use "screen" for the whole display and "region" for exact coordinates in points. \
    Use "interactive" only when the user should pick the area themselves, since it waits for them.
    - Every tool takes and returns ids. An id is the absolute path of the screenshot package; keep it to read, rename, move, copy or delete later.
    - To find an earlier screenshot, use search_screenshots for words seen in it (OCR text and names) and \
    list_screenshots to browse by folder, app or date. Then get_screenshot to look at it.
    - The user leaves numbered feedback notes on screenshots (pins with a comment each). get_screenshot returns them as notes; treat each one as a request to act on at that spot.
    - Give screenshots short descriptive names with rename_screenshot, or pass name and folder to take_screenshot directly. \
    Call list_folders before inventing new folders, and reuse the existing ones.
    - To record the screen, call list_recording_targets, then start_recording (with duration_seconds to let it stop by itself) \
    and stop_recording. Recordings are saved in the library as videos; list_screenshots with type "video" finds them.
    - organize_library files unfiled screenshots by source app and site, like the app does on its own.
    - delete_screenshots moves to the macOS Trash, so the user can restore them. Only delete when the user asks.
    - Images come back downscaled (max_size, default 1568 px). "framed" renders the user's background and padding; \
    "original" is the raw pixels.
    - Screenshots stay on this Mac. Nothing here talks to the network.\(Cloud.isAvailable ? " Only share_screenshot uploads, to the user's Scrunny Cloud, and returns a share link, so call it only when the user wants a link." : "")
    """

    private static func schema(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
        var schema: [String: Any] = ["type": "object", "properties": properties, "additionalProperties": false]
        if !required.isEmpty {
            schema["required"] = required
        }
        return schema
    }

    private static let idProperty: [String: Any] = ["type": "string", "description": "Screenshot id, as returned by the other tools."]
    private static let idsProperty: [String: Any] = ["type": "array", "items": ["type": "string"], "minItems": 1, "description": "Screenshot ids."]
    private static let variantProperty: [String: Any] = [
        "type": "string", "enum": ["original", "framed"],
        "description": "\"original\" is the raw capture; \"framed\" is rendered with the user's background, padding and annotations."
    ]
    private static let maxSizeProperty: [String: Any] = [
        "type": "integer", "minimum": 64, "maximum": 4096, "default": 1568,
        "description": "Longest side of the returned image, in pixels."
    ]
    private static let readOnly: [String: Any] = ["readOnlyHint": true, "openWorldHint": false]

    static let tools: [[String: Any]] = allTools.filter { Cloud.isAvailable || $0["name"] as? String != "share_screenshot" }

    private static let allTools: [[String: Any]] = [
        [
            "name": "take_screenshot",
            "title": "Take screenshot",
            "description": "Capture the screen, one app's frontmost window, a region or a user-selected area, save it in the Scrunny library and return it as an image with its metadata. Without folder, Scrunny files it by source app like a normal capture. Returns {id, name, path, folder, app, width, height, created_at}.",
            "inputSchema": schema([
                "target": ["type": "string", "enum": ["screen", "window", "region", "interactive"], "default": "screen",
                           "description": "screen: a whole display. window: the frontmost on-screen window of app. region: x, y, width, height. interactive: the user drags a selection (waits for them)."],
                "app": ["type": "string", "description": "App name or bundle id. Required for target window, e.g. \"Safari\" or \"com.apple.Safari\"."],
                "display": ["type": "integer", "minimum": 1, "description": "Display number for target screen. 1 is the main display."],
                "x": ["type": "integer", "description": "Region left edge, in points from the top-left of the main display."],
                "y": ["type": "integer", "description": "Region top edge, in points from the top-left of the main display."],
                "width": ["type": "integer", "minimum": 1, "description": "Region width in points."],
                "height": ["type": "integer", "minimum": 1, "description": "Region height in points."],
                "name": ["type": "string", "description": "Name for the screenshot. Defaults to the capture date."],
                "folder": ["type": "string", "description": "Folder path like \"Safari/Design\", created if missing. Overrides automatic filing."],
                "framed": ["type": "boolean", "default": false, "description": "Return (and copy) the version framed with the user's default background."],
                "copy": ["type": "boolean", "default": false, "description": "Also put the image on the clipboard."],
                "max_size": maxSizeProperty
            ]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false]
        ],
        [
            "name": "list_screenshots",
            "title": "List screenshots",
            "description": "Browse the library, newest first, filtered by type, folder, source app, date range or name. Returns items {id, name, type, folder, app, created_at, size_bytes, has_text} and next_cursor for the next page. Screenshots only by default; videos are screen recordings.",
            "inputSchema": schema([
                "type": ["type": "string", "enum": ["screenshot", "video", "all"], "default": "screenshot", "description": "Which kind of items to list."],
                "folder": ["type": "string", "description": "Folder path like \"Safari\"; includes its subfolders. Use \"\" for screenshots outside any folder."],
                "app": ["type": "string", "description": "Source app name or bundle id."],
                "since": ["type": "string", "description": "ISO 8601 date or date-time; only screenshots taken at or after it."],
                "until": ["type": "string", "description": "ISO 8601 date or date-time; only screenshots taken at or before it."],
                "query": ["type": "string", "description": "Substring of the screenshot name."],
                "limit": ["type": "integer", "minimum": 1, "maximum": 200, "default": 30],
                "cursor": ["type": "string", "description": "next_cursor from the previous page."]
            ]),
            "annotations": readOnly
        ],
        [
            "name": "search_screenshots",
            "title": "Search screenshots",
            "description": "Find screenshots by the text visible in them (OCR, Portuguese and English) and by name. Returns the newest matches with a short snippet. Text is read lazily: ocr_pending > 0 means some screenshots were not read yet, so searching again can find more.",
            "inputSchema": schema([
                "text": ["type": "string", "description": "Words or phrase to look for."],
                "limit": ["type": "integer", "minimum": 1, "maximum": 100, "default": 20]
            ], required: ["text"]),
            "annotations": readOnly
        ],
        [
            "name": "get_screenshot",
            "title": "Get screenshot",
            "description": "Look at one screenshot: returns its metadata, its OCR text if already read, the user's numbered feedback notes (number, x and y in original image pixels, comment), and the image.",
            "inputSchema": schema(["id": idProperty, "variant": variantProperty, "max_size": maxSizeProperty], required: ["id"]),
            "annotations": readOnly
        ],
        [
            "name": "rename_screenshot",
            "title": "Rename screenshot",
            "description": "Give a screenshot a new name. Slashes and leading dots are replaced, and a number is added if the name is taken. Returns the new id.",
            "inputSchema": schema(["id": idProperty, "name": ["type": "string", "description": "New name, without extension."]], required: ["id", "name"]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        ],
        [
            "name": "move_screenshots",
            "title": "Move screenshots",
            "description": "Move screenshots into a folder, creating it if missing. The folder is a path of up to 2 levels like \"Safari/Design\"; use \"\" to take them out of every folder. Returns the new ids.",
            "inputSchema": schema(["ids": idsProperty, "folder": ["type": "string", "description": "Destination folder path."]], required: ["ids", "folder"]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        ],
        [
            "name": "list_folders",
            "title": "List folders",
            "description": "The library's folder tree with counts: count is direct screenshots, total includes subfolders. Also returns how many screenshots are unfiled.",
            "inputSchema": schema([:]),
            "annotations": readOnly
        ],
        [
            "name": "create_folder",
            "title": "Create folder",
            "description": "Create a folder, optionally inside a top-level parent. Reuses the folder if it already exists.",
            "inputSchema": schema([
                "name": ["type": "string", "description": "Folder name."],
                "parent": ["type": "string", "description": "Top-level folder to create it in."]
            ], required: ["name"]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        ],
        [
            "name": "delete_screenshots",
            "title": "Delete screenshots",
            "description": "Move screenshots to the macOS Trash. The user can restore them from there. Only use when the user asks to delete.",
            "inputSchema": schema(["ids": idsProperty], required: ["ids"]),
            "annotations": ["readOnlyHint": false, "destructiveHint": true, "openWorldHint": false]
        ],
        [
            "name": "organize_library",
            "title": "Organize library",
            "description": "File every unfiled screenshot into folders by source app and website, following the user's rules. Screenshots the user placed by hand stay put.",
            "inputSchema": schema([:]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        ],
        [
            "name": "copy_screenshot",
            "title": "Copy screenshot",
            "description": "Put a screenshot on the clipboard so the user can paste it anywhere. Defaults to the framed version.",
            "inputSchema": schema(["id": idProperty, "variant": variantProperty], required: ["id"]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        ],
        [
            "name": "share_screenshot",
            "title": "Share screenshot",
            "description": "Upload a screenshot (framed, like copy_screenshot) or a recording (its latest export, or the raw video) to the user's Scrunny Cloud and return its share link. If it was already uploaded and has not changed, returns the same link without uploading again. Needs a connected Scrunny Cloud account with an active plan. Returns {id, shareUrl}.",
            "inputSchema": schema(["id": ["type": "string", "description": "Screenshot or recording id, as returned by the other tools."]], required: ["id"]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": true]
        ],
        [
            "name": "list_recording_targets",
            "title": "List recording targets",
            "description": "List what start_recording can record: displays {id, name, width, height, main} and on-screen windows {id, app, title, width, height}.",
            "inputSchema": schema([:]),
            "annotations": readOnly
        ],
        [
            "name": "start_recording",
            "title": "Start recording",
            "description": "Record the screen into the Scrunny library as a video (Scrunny Pro). Pick one target: display, window or area; with none, the main display. Without duration_seconds it returns {status: \"started\"} and keeps recording until stop_recording. With duration_seconds it waits, stops by itself and returns {id, path, duration, folder} like stop_recording.",
            "inputSchema": schema([
                "display": ["type": "integer", "description": "Display id from list_recording_targets."],
                "window": ["type": "integer", "description": "Window id from list_recording_targets."],
                "area": schema([
                    "x": ["type": "integer", "description": "Left edge, in points from the top-left of the main display."],
                    "y": ["type": "integer", "description": "Top edge, in points from the top-left of the main display."],
                    "width": ["type": "integer", "minimum": 1],
                    "height": ["type": "integer", "minimum": 1]
                ], required: ["x", "y", "width", "height"]),
                "duration_seconds": ["type": "integer", "minimum": 1, "description": "Stop automatically after this many seconds and return the result."],
                "mic": ["type": "boolean", "default": false, "description": "Record the microphone."],
                "system_audio": ["type": "boolean", "default": false, "description": "Record the audio playing on the Mac."],
                "webcam": ["type": "boolean", "default": false, "description": "Show and record the webcam bubble."],
                "countdown": ["type": "boolean", "default": false, "description": "Show the 3-2-1 countdown before recording."]
            ]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false]
        ],
        [
            "name": "stop_recording",
            "title": "Stop recording",
            "description": "Stop the current recording and save it in the library. Returns {id, path of screen.mp4, duration in seconds, folder}.",
            "inputSchema": schema([:]),
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        ],
        [
            "name": "recording_status",
            "title": "Recording status",
            "description": "Whether a recording is running and how many seconds it has been going. Returns {recording, elapsed}.",
            "inputSchema": schema([:]),
            "annotations": readOnly
        ]
    ]
}
