//
//  GetALT.swift
//  GetALT
//
//  Created by fix on 2026/12/13.
//  Assisted by ChatGPT.
//  Copyright (c) 2026 fix
//  SPDX-License-Identifier: MIT
//

import Foundation
import FoundationModels
import Darwin
import ImageIO
import AppKit
import UserNotifications

// MARK: - Settings
// Supported ALT languages, user preferences, and analysis settings.
let supportedLanguages = ["English", "Japanese"]
let defaultLanguage = "English"
let languagePreferenceKey = "ALTLanguage"

let savedLanguage = UserDefaults.standard
    .string(forKey: languagePreferenceKey) ?? defaultLanguage

let language = supportedLanguages.contains(savedLanguage)
    ? savedLanguage
    : defaultLanguage
let timeoutSeconds = 20

// Built-in templates used when no custom template exists.
let defaultHTMLTemplate = """
<img src="%readablefilename%" alt="%alt%" width="%width%" height="%height%">
"""

let defaultMarkdownTemplate = """
![%alt%](%readablefilename%)
"""

// Generate a prompt for the requested ALT language.
func makePrompt(language: String) -> String {
    let maxLength = ["English": 120, "Japanese": 80][language] ?? 120

    return """
    Analyze the image and generate concise alternative text (ALT text) in \(language) for use in an HTML img element.

    - Focus on the main subject of the image.
    - Describe it clearly and specifically.
    - Do not guess or invent information.
    - Avoid subjective judgments.
    - Include important visible text only when it can be read reliably.
    - Omit uncertain names, dates, numbers, and other details.
    - Avoid redundant expressions such as "image of" or "photo of".
    - Use a short descriptive phrase, not a complete sentence.
    - In Japanese, prefer a phrase ending with a noun.
    - Avoid unnecessary punctuation.
    - Prefer omitting a final period (.) or Japanese full stop (。).
    - Aim for no more than \(maxLength) characters.
    - Output only the ALT text.
    - Do not include introductions, explanations, or enclosing quotation marks.
    """
}

// MARK: - CLI Mode
let cliArguments = Array(CommandLine.arguments.dropFirst())
let isCLI = cliArguments.first == "--cli"

// Display version information without launching the GUI.
if cliArguments == ["--version"] ||
   cliArguments == ["--cli", "--version"] {
    let version = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String ?? "Unknown"

    let buildNumber = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleVersion"
    ) as? String ?? "Unknown"

    print("GetALT \(version) (\(buildNumber))")
    exit(0)
}

// Display command-line usage and available options.
if cliArguments == ["--help"] ||
   cliArguments == ["--cli", "--help"] {
    print("""
    GetALT - Generate ALT text with Apple Intelligence

    Usage:
      getalt --cli [options] <image>...
      getalt --version
      getalt --help

    Options:
      --cli                   Run in CLI mode
      --html                  Output HTML (default)
      --markdown              Output Markdown
      --plain-text            Output Plain Text
      --template <filename>   Specify a custom template
      --lang <en|ja>           Override the ALT generation language
      --version               Display version information
      --help                  Display this help message
    """)
    exit(0)
}

// MARK: - Output Format
enum OutputFormat: String {
    case html
    case markdown
    case plainText = "plain-text"

    var defaultTemplate: String {
        switch self {
        case .html:
            return defaultHTMLTemplate
        case .markdown:
            return defaultMarkdownTemplate
        case .plainText:
            return "%alt%"
        }
    }

    func escapeALT(_ alt: String) -> String {
        switch self {
        case .html:
            return escapeHTML(alt)
        case .markdown:
            return escapeMarkdown(alt)
        case .plainText:
            return alt
        }
    }
}

// MARK: - HTML Escape
func escapeHTML(_ text: String) -> String {
    // Escape ampersands first to avoid escaping newly generated HTML entities.
    return text
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&#39;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
}

// MARK: - Markdown Escape
func escapeMarkdown(_ text: String) -> String {
    // Escape Markdown punctuation and keep the ALT text on a single line.
    let specialCharacters = "\\[]*_`&<>!~|"
    let singleLine = text.split(whereSeparator: { $0.isNewline })
        .joined(separator: " ")

    return singleLine.map { character in
        specialCharacters.contains(character)
            ? "\\" + String(character)
            : String(character)
    }.joined()
}

// MARK: - Processing Error
struct GetALTError: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}

// MARK: - Template Loading
let templatePlaceholderPattern = #/%(?:filename|rawfilename|readablefilename|path|alt|width|height)%/#
func loadTemplate(
    from directory: URL,
    format: OutputFormat,
    customFilename: String?
) throws -> String {
    let filename = customFilename
        ?? "template-\(format.rawValue).txt"

    let url = directory.appendingPathComponent(filename)
    let template: String

    do {
        template = try String(contentsOf: url, encoding: .utf8)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
        guard customFilename == nil else {
            throw GetALTError(message: "Template file not found.")
        }

        template = format.defaultTemplate
    } catch {
        throw GetALTError(message: "Unable to read template file.")
    }

    guard template.firstMatch(of: templatePlaceholderPattern) != nil else {
        throw GetALTError(message: "Invalid template.")
    }

    return template
}

// MARK: - Image Information
struct ImageInfo {
    let encodedFilename: String
    let readableFilename: String
    let width: Int
    let height: Int
}

func readImageInfo(from imageURL: URL) throws -> ImageInfo {
    let supportedExtensions = ["jpg", "jpeg", "png", "gif", "webp", "avif"]

    guard supportedExtensions.contains(
        imageURL.pathExtension.lowercased()
    ) else {
        throw GetALTError(message: "Unsupported image format.")
    }

    let fileManager = FileManager.default
    var isDirectory: ObjCBool = false

    guard fileManager.fileExists(
        atPath: imageURL.path,
        isDirectory: &isDirectory
    ), !isDirectory.boolValue else {
        throw GetALTError(message: "Image file not found.")
    }

    guard fileManager.isReadableFile(atPath: imageURL.path) else {
        throw GetALTError(message: "Unable to read image file.")
    }

    // Read pixel dimensions without resizing the image.
    guard
        let imageSource = CGImageSourceCreateWithURL(
            imageURL as CFURL, nil
        ),
        let properties = CGImageSourceCopyPropertiesAtIndex(
            imageSource, 0, nil
        ) as? [CFString: Any],
        let width = properties[kCGImagePropertyPixelWidth] as? Int,
        let height = properties[kCGImagePropertyPixelHeight] as? Int
    else {
        throw GetALTError(message: "Unable to obtain image dimensions.")
    }

    // Percent-encode the filename.
    let allowedCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    guard let encodedFilename = imageURL.lastPathComponent
        .addingPercentEncoding(withAllowedCharacters: allowedCharacters)
    else {
        throw GetALTError(message: "Unable to encode filename.")
    }

    // Preserve readable Unicode characters and percent-encode unsafe ones.
    let readableCharacters = CharacterSet.alphanumerics
        .union(.punctuationCharacters)
        .union(.symbols)

    let readableFilename = imageURL.lastPathComponent.unicodeScalars.map { scalar in
        if allowedCharacters.contains(scalar)
            || (scalar.value > 0x7F && readableCharacters.contains(scalar)) {
            return String(scalar)
        }

        return String(scalar).utf8.map {
            String(format: "%%%02X", $0)
        }.joined()
    }.joined()

    // Swap dimensions for orientations that rotate the image by 90 degrees.
    let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
    let swapsDimensions = (5...8).contains(orientation)

    return ImageInfo(
        encodedFilename: encodedFilename,
        readableFilename: readableFilename,
        width: swapsDimensions ? height : width,
        height: swapsDimensions ? width : height
    )
}

// MARK: - Template Rendering
func renderTemplate(
    _ template: String,
    format: OutputFormat,
    imageURL: URL,
    imageInfo: ImageInfo,
    alt: String
) -> String {
    let replacements = [
        "%filename%": imageInfo.encodedFilename,
        "%rawfilename%": imageURL.lastPathComponent,
        "%readablefilename%": imageInfo.readableFilename,
        "%path%": imageURL.path,
        "%alt%": format.escapeALT(alt),
        "%width%": String(imageInfo.width),
        "%height%": String(imageInfo.height)
    ]

    // Replace placeholders only in the original template.
    return template.replacing(templatePlaceholderPattern) { match in
        let placeholder = String(match.output)
        return replacements[placeholder] ?? placeholder
    }
}

// MARK: - AI Analysis
@MainActor
func generateALT(
    from imageURL: URL,
    model: SystemLanguageModel,
    language: String
) async throws -> String {
    return try await withCheckedThrowingContinuation { continuation in
        var completed = false
        var analysisTask: Task<Void, Never>?
        var timeoutTask: Task<Void, Never>?

        // Accept only the first result and cancel the other task.
        @MainActor
        func complete(_ result: Result<String, Error>) {
            guard !completed else { return }

            completed = true
            analysisTask?.cancel()
            timeoutTask?.cancel()
            analysisTask = nil
            timeoutTask = nil

            continuation.resume(with: result)
        }

        analysisTask = Task { @MainActor in
            do {
                let session = LanguageModelSession(model: model)

                // Provide the image before the prompt.
                let response = try await session.respond {
                    Attachment(imageURL: imageURL)
                    makePrompt(language: language)
                }

                let alt = response.content.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

                guard !alt.isEmpty else {
                    complete(.failure(GetALTError(message: "Empty ALT text.")))
                    return
                }

                complete(.success(alt))
            } catch {
                complete(.failure(GetALTError(message: "Image analysis failed.")))
            }
        }

        timeoutTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(timeoutSeconds))
            } catch {
                return
            }

            complete(.failure(GetALTError(message: "Operation timed out.")))
        }
    }
}

// MARK: - Image Processing
@MainActor
func processImage(
    at imageURL: URL,
    template: String,
    format: OutputFormat,
    language: String
) async throws -> String {
    let imageInfo = try readImageInfo(from: imageURL)
    let alt: String

    if template.contains("%alt%") {
        let model = SystemLanguageModel.default

        guard model.isAvailable else {
            throw GetALTError(message: "Apple Intelligence is unavailable.")
        }

        alt = try await generateALT(
            from: imageURL,
            model: model,
            language: language
        )
    } else {
        alt = ""
    }

    return renderTemplate(
        template,
        format: format,
        imageURL: imageURL,
        imageInfo: imageInfo,
        alt: alt
    )
}

// MARK: - Notification
@MainActor
func notify(_ message: String) async {
    let center = UNUserNotificationCenter.current()

    do {
        // Leave notification permissions and sound settings to macOS.
        let granted = try await center.requestAuthorization(
            options: [.alert, .sound]
        )

        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = "GetALT"
        content.body = message
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        try await center.add(request)
    } catch {
        print("Notification failed: \(error)")
    }
}

// MARK: - Completion Handling
enum ImageResult {
    case success(String)
    case failure(filename: String, message: String)
}

@MainActor
func finish(
    _ output: String,
    message: String,
    status: Int32,
    errors: [String] = []
) async -> Never {
    if isCLI {
        if !output.isEmpty {
            let text = output.last?.isNewline == true ? output : output + "\n"
            FileHandle.standardOutput.write(Data(text.utf8))
        }

        for error in errors {
            FileHandle.standardError.write(Data("GetALT: \(error)\n".utf8))
        }

        exit(status)
    }

    // Write the result before notifying the user.
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()

    guard pasteboard.setString(output, forType: .string) else {
        print("Unable to write to clipboard.")
        await notify("Unable to write to clipboard.")
        exit(1)
    }

    await notify(message)
    exit(status)
}

@MainActor
func fail(_ message: String) async -> Never {
    await finish(
        isCLI ? "" : "<!-- GetALT: \(escapeHTML(message)) -->",
        message: message,
        status: 1,
        errors: [message]
    )
}

@MainActor
func finishImages(
    _ results: [ImageResult],
    requiresALT: Bool
) async -> Never {
    var outputs: [String] = []
    var errors: [String] = []
    var firstFailure: (filename: String, message: String)? = nil

    for result in results {
        switch result {
        case .success(let output):
            outputs.append(output)
        case .failure(let filename, let message):
            let name = filename
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\n", with: "\\n")
            let error = "\(name) — \(message)"
            errors.append(error)

            if firstFailure == nil {
                firstFailure = (filename: name, message: message)
            }

            if !isCLI {
                outputs.append("<!-- GetALT: \(escapeHTML(error)) -->")
            }
        }
    }

    // Preserve template line endings and separate consecutive results.
    var output = ""

    for item in outputs {
        if !output.isEmpty && output.last?.isNewline != true {
            output += "\n"
        }

        output += item
    }

    let message: String

    if let firstFailure {
        let remaining = errors.count - 1
        let summary = remaining > 0
            ? "\(firstFailure.message) (+\(remaining) more)"
            : firstFailure.message

        message = "\(summary)\n\n\(firstFailure.filename)"
    } else if results.count > 1 {
        message = "Processed \(results.count) images. Copied to clipboard."
    } else {
        message = requiresALT
            ? "ALT text generated. Copied to clipboard."
            : "Copied to clipboard."
    }

    await finish(
        output,
        message: message,
        status: errors.isEmpty ? 0 : 1,
        errors: errors
    )
}

// MARK: - Progress Bar
@MainActor
func showProgressPanel() -> (panel: NSPanel, label: NSTextField) {
    // Show a floating progress panel without activating the app.
    let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 320, height: 90),
        styleMask: [.titled, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )

    panel.title = "GetALT"
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false

    let label = NSTextField(labelWithString: "Generating ALT text...")
    label.frame = NSRect(x: 20, y: 50, width: 280, height: 20)
    label.alignment = .center

    let progressBar = NSProgressIndicator(
        frame: NSRect(x: 25, y: 22, width: 270, height: 16)
    )

    progressBar.style = .bar
    progressBar.isIndeterminate = true

    panel.contentView?.addSubview(label)
    panel.contentView?.addSubview(progressBar)

    panel.center()
    panel.orderFrontRegardless()
    progressBar.startAnimation(nil)

    return (panel, label)
}

// MARK: - Settings Dialog
@MainActor
final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(
            [.command, .shift, .option, .control]
        )

        // Handle Command-W and Command-Q without a main menu.
        if modifiers == .command,
           let key = event.charactersIgnoringModifiers?.lowercased(),
           ["w", "q"].contains(key) {
            performClose(nil)
            return true
        }

        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class SettingsActions: NSObject, NSWindowDelegate {
    private let templateDirectory: URL

    init(templateDirectory: URL) {
        self.templateDirectory = templateDirectory
        super.init()
    }

    @objc func saveSettings(_ sender: NSButton) {
        NSApplication.shared.stopModal(withCode: .OK)
    }

    @objc func cancelSettings(_ sender: NSButton) {
        NSApplication.shared.stopModal(withCode: .cancel)
    }

    // End the modal session without saving changes.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApplication.shared.stopModal(withCode: .cancel)
        return false
    }

    @objc func openGitHub(_ sender: NSButton) {
        guard let url = URL(string: "https://github.com/fixdot/getalt") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @objc func openTemplatesFolder(_ sender: NSButton) {
        openFolder(templateDirectory)
    }

    @objc func openServicesFolder(_ sender: NSButton) {
        let servicesDirectory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Services", isDirectory: true)
        openFolder(servicesDirectory)
    }

    private func openFolder(_ directory: URL) {
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )

            guard NSWorkspace.shared.open(directory) else {
                throw GetALTError(message: "Finder could not open the folder.")
            }
        } catch {
            let errorAlert = NSAlert()
            errorAlert.messageText = "Unable to open folder."
            errorAlert.informativeText = "\(directory.path)\n\n\(error.localizedDescription)"
            errorAlert.alertStyle = .warning
            errorAlert.runModal()
        }
    }
}

@MainActor
func showSettings(templateDirectory: URL) {
    let actions = SettingsActions(templateDirectory: templateDirectory)

    let window = SettingsWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 434),
        styleMask: [.titled, .closable],
        backing: .buffered,
        defer: false
    )
    window.title = "GetALT Settings"
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    // Keep the settings window on its original Space.
    window.collectionBehavior = .managed
    window.delegate = actions

    let iconView = NSImageView(image: NSApplication.shared.applicationIconImage)
    iconView.frame = NSRect(x: 19, y: 349, width: 64, height: 64)
    iconView.imageScaling = .scaleProportionallyUpOrDown

    let nameLabel = NSTextField(labelWithString: "GetALT")
    nameLabel.font = .systemFont(ofSize: 20, weight: .semibold)
    nameLabel.frame = NSRect(x: 100, y: 384, width: 176, height: 26)

    let version = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String ?? "Unknown"

    let buildNumber = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleVersion"
    ) as? String ?? "Unknown"

    let versionLabel = NSTextField(
        labelWithString: "Version \(version) (\(buildNumber))"
    )
    versionLabel.font = .systemFont(ofSize: 13)
    versionLabel.textColor = .secondaryLabelColor
    versionLabel.frame = NSRect(x: 100, y: 364, width: 176, height: 18)

    let githubButton = NSButton(
        title: "https://github.com/fixdot/getalt",
        target: actions,
        action: #selector(SettingsActions.openGitHub(_:))
    )
    githubButton.isBordered = false
    githubButton.alignment = .left
    githubButton.attributedTitle = NSAttributedString(
        string: githubButton.title,
        attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]
    )
    githubButton.frame = NSRect(x: 24, y: 326, width: 252, height: 18)

    let copyrightLabel = NSTextField(labelWithString: "Copyright © 2026 fix")
    copyrightLabel.font = .systemFont(ofSize: 11)
    copyrightLabel.textColor = .secondaryLabelColor
    copyrightLabel.frame = NSRect(x: 24, y: 306, width: 252, height: 16)

    let infoSeparator = NSBox()
    infoSeparator.boxType = .custom
    infoSeparator.borderWidth = 0
    infoSeparator.titlePosition = .noTitle
    infoSeparator.fillColor = .separatorColor
    infoSeparator.frame = NSRect(x: 24, y: 286, width: 252, height: 2)

    let languageLabel = NSTextField(labelWithString: "ALT generation language:")
    languageLabel.frame = NSRect(x: 24, y: 204, width: 252, height: 20)

    let settingsLabel = NSTextField(labelWithString: "GetALT Settings")
    settingsLabel.font = .boldSystemFont(ofSize: 15)
    settingsLabel.frame = NSRect(x: 24, y: 244, width: 252, height: 20)

    let popup = NSPopUpButton(
        frame: NSRect(x: 24, y: 165, width: 252, height: 26),
        pullsDown: false
    )
    popup.addItems(withTitles: supportedLanguages)
    popup.selectItem(withTitle: language)

    let cancelButton = NSButton(
        title: "Cancel",
        target: actions,
        action: #selector(SettingsActions.cancelSettings(_:))
    )
    cancelButton.bezelStyle = .rounded
    cancelButton.frame = NSRect(x: 24, y: 120, width: 114, height: 32)
    cancelButton.keyEquivalent = "\u{1b}"

    let saveButton = NSButton(
        title: "Save",
        target: actions,
        action: #selector(SettingsActions.saveSettings(_:))
    )
    saveButton.bezelStyle = .rounded
    saveButton.frame = NSRect(x: 162, y: 120, width: 114, height: 32)
    saveButton.keyEquivalent = "\r"

    let folderSeparator = NSBox()
    folderSeparator.boxType = .custom
    folderSeparator.borderWidth = 0
    folderSeparator.titlePosition = .noTitle
    folderSeparator.fillColor = .separatorColor
    folderSeparator.frame = NSRect(x: 24, y: 100, width: 252, height: 1.5)

    let folderLabel = NSTextField(labelWithString: "Open folder:")
    folderLabel.frame = NSRect(x: 24, y: 62, width: 252, height: 20)

    let templatesButton = NSButton(
        title: "Templates",
        target: actions,
        action: #selector(SettingsActions.openTemplatesFolder(_:))
    )
    templatesButton.bezelStyle = .flexiblePush
    templatesButton.frame = NSRect(x: 24, y: 20, width: 114, height: 28)
    templatesButton.image = NSImage(
        systemSymbolName: "folder",
        accessibilityDescription: nil
    )
    templatesButton.imagePosition = .imageLeading

    let servicesButton = NSButton(
        title: "Services",
        target: actions,
        action: #selector(SettingsActions.openServicesFolder(_:))
    )
    servicesButton.bezelStyle = .flexiblePush
    servicesButton.frame = NSRect(x: 162, y: 20, width: 114, height: 28)
    servicesButton.image = NSImage(
        systemSymbolName: "folder",
        accessibilityDescription: nil
    )
    servicesButton.imagePosition = .imageLeading

    window.contentView?.addSubview(iconView)
    window.contentView?.addSubview(nameLabel)
    window.contentView?.addSubview(versionLabel)
    window.contentView?.addSubview(githubButton)
    window.contentView?.addSubview(copyrightLabel)
    window.contentView?.addSubview(infoSeparator)
    window.contentView?.addSubview(settingsLabel)
    window.contentView?.addSubview(languageLabel)
    window.contentView?.addSubview(popup)
    window.contentView?.addSubview(cancelButton)
    window.contentView?.addSubview(saveButton)
    window.contentView?.addSubview(folderSeparator)
    window.contentView?.addSubview(folderLabel)
    window.contentView?.addSubview(templatesButton)
    window.contentView?.addSubview(servicesButton)
    window.defaultButtonCell = saveButton.cell as? NSButtonCell
    window.initialFirstResponder = popup

    window.center()
    window.makeKeyAndOrderFront(nil)

    // Request activation via NSWorkspace because direct activation may fail for accessory apps.
    NSWorkspace.shared.openApplication(
        at: Bundle.main.bundleURL,
        configuration: .init(),
        completionHandler: nil
    )

    let response = withExtendedLifetime(actions) {
        NSApplication.shared.runModal(for: window)
    }
    window.orderOut(nil)

    if response == .OK,
       let selectedLanguage = popup.titleOfSelectedItem {
        UserDefaults.standard.set(
            selectedLanguage,
            forKey: languagePreferenceKey
        )
    }
}

// MARK: - Main
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

Task { @MainActor in
    // Create the template directory if it does not exist.
    let templateDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/GetALT")

    do {
        try FileManager.default.createDirectory(
            at: templateDirectory,
            withIntermediateDirectories: true
        )
    } catch {
        FileHandle.standardError.write(
            Data("Unable to create template directory: \(error)\n".utf8)
        )
    }

    // Show settings when launched without arguments.
    if CommandLine.arguments.count == 1 {
        showSettings(templateDirectory: templateDirectory)
        app.terminate(nil)
        return
    }

    // Parse options before the image filenames.
    var arguments = cliArguments
    if isCLI {
        arguments.removeFirst()
    }

    var format: OutputFormat = .html
    var customTemplateFilename: String? = nil
    var generationLanguage = language

    while let option = arguments.first, option.hasPrefix("--") {
        switch option {
        case "--template":
            guard arguments.count >= 2 else {
                await fail("No template specified.")
            }

            let filename = arguments[1]

            guard !filename.isEmpty,
                  !filename.hasPrefix("--"),
                  !filename.contains("/"),
                  filename != ".",
                  filename != ".."
            else {
                await fail("Invalid template filename.")
            }

            customTemplateFilename = filename
            arguments.removeFirst(2)

        case "--lang":
            guard arguments.count >= 2 else {
                await fail("No language specified.")
            }

            switch arguments[1] {
            case "en":
                generationLanguage = "English"
            case "ja":
                generationLanguage = "Japanese"
            default:
                await fail("Invalid language. Use en or ja.")
            }

            arguments.removeFirst(2)

        default:
            guard let selectedFormat = OutputFormat(
                rawValue: String(option.dropFirst(2))
            ) else {
                await fail("Invalid option: \(option)")
            }

            format = selectedFormat
            arguments.removeFirst()
        }
    }

    guard !arguments.isEmpty else {
        await fail("No image selected.")
    }

    // Preserve CLI argument order and sort Finder selections by filename.
    let imageURLs = arguments.map { URL(fileURLWithPath: $0) }
    let orderedURLs = isCLI ? imageURLs : imageURLs.sorted {
        let comparison = $0.lastPathComponent.localizedStandardCompare(
            $1.lastPathComponent
        )

        if comparison == .orderedSame {
            return $0.path < $1.path
        }

        return comparison == .orderedAscending
    }

    // Load and validate the selected template.
    let template: String

    do {
        template = try loadTemplate(
            from: templateDirectory,
            format: format,
            customFilename: customTemplateFilename
        )
    } catch {
        await fail(error.localizedDescription)
    }

    let requiresALT = template.contains("%alt%")
    let progress: (panel: NSPanel, label: NSTextField)? = !isCLI && requiresALT
        ? showProgressPanel()
        : nil

    var results: [ImageResult] = []

    // Process each image independently and continue after errors.
    for (index, imageURL) in orderedURLs.enumerated() {
        if orderedURLs.count > 1 {
            progress?.label.stringValue = "Generating ALT text... (\(index + 1)/\(orderedURLs.count))"
        }
        do {
            let output = try await processImage(
                at: imageURL,
                template: template,
                format: format,
                language: generationLanguage
            )

            results.append(.success(output))
        } catch {
            results.append(
                .failure(
                    filename: imageURL.lastPathComponent,
                    message: error.localizedDescription
                )
            )
        }
    }
    progress?.panel.close()
    await finishImages(results, requiresALT: requiresALT)
}

// Keep AppKit responsive while the asynchronous analysis and notifications run.
app.run()
