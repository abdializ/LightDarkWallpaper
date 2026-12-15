import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Dynamic HEIC Builder

enum WallpaperError: LocalizedError {
    case failedToLoadImage(URL)
    case failedToCreateDestination
    case failedToEncodeMetadata
    case failedToFinalize

    var errorDescription: String? {
        switch self {
        case .failedToLoadImage(let url):
            return "Could not load image: \(url.lastPathComponent)"
        case .failedToCreateDestination:
            return "Could not create HEIC output file."
        case .failedToEncodeMetadata:
            return "Could not encode Apple Dynamic Wallpaper metadata."
        case .failedToFinalize:
            return "Could not finalize HEIC wallpaper file."
        }
    }
}

struct DynamicHEICBuilder {
    static func createLightDarkHEIC(lightURL: URL, darkURL: URL, outputURL: URL) throws {
        guard let lightSource = CGImageSourceCreateWithURL(lightURL as CFURL, nil),
              let lightImage = CGImageSourceCreateImageAtIndex(lightSource, 0, nil) else {
            throw WallpaperError.failedToLoadImage(lightURL)
        }

        guard let darkSource = CGImageSourceCreateWithURL(darkURL as CFURL, nil),
              let darkImage = CGImageSourceCreateImageAtIndex(darkSource, 0, nil) else {
            throw WallpaperError.failedToLoadImage(darkURL)
        }

        // Apple's appearance metadata: binary plist {"l": 0, "d": 1} base64-encoded
        let plistDict: [String: Int] = ["l": 0, "d": 1]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plistDict,
            format: .binary,
            options: 0
        )
        let base64Plist = plistData.base64EncodedString()

        let metadata = CGImageMetadataCreateMutable()
        let namespace = "http://ns.apple.com/namespace/1.0/" as CFString
        let prefix = "apple_desktop" as CFString

        guard CGImageMetadataRegisterNamespaceForPrefix(metadata, namespace, prefix, nil) else {
            throw WallpaperError.failedToEncodeMetadata
        }

        guard let tag = CGImageMetadataTagCreate(
            namespace,
            prefix,
            "apr" as CFString,
            .string,
            base64Plist as CFString
        ) else {
            throw WallpaperError.failedToEncodeMetadata
        }

        guard CGImageMetadataSetTagWithPath(metadata, nil, "apple_desktop:apr" as CFString, tag) else {
            throw WallpaperError.failedToEncodeMetadata
        }

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.heic.identifier as CFString,
            2,
            nil
        ) else {
            throw WallpaperError.failedToCreateDestination
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.92
        ]

        CGImageDestinationAddImageAndMetadata(destination, lightImage, metadata, options as CFDictionary)
        CGImageDestinationAddImage(destination, darkImage, options as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            throw WallpaperError.failedToFinalize
        }
    }
}

// MARK: - Menu Bar App Delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var lightURL: URL?
    private var darkURL: URL?
    private var lastOutputURL: URL?

    private let defaults = UserDefaults.standard
    private let lightURLKey = "savedLightWallpaperPath"
    private let darkURLKey = "savedDarkWallpaperPath"
    private let lastOutputURLKey = "savedLastOutputPath"

    private let lightStatusItem = NSMenuItem(title: "Light: Not selected", action: nil, keyEquivalent: "")
    private let darkStatusItem = NSMenuItem(title: "Dark: Not selected", action: nil, keyEquivalent: "")
    private let chooseLightItem = NSMenuItem(title: "Choose Light Mode Image…", action: #selector(pickLightImage), keyEquivalent: "l")
    private let chooseDarkItem = NSMenuItem(title: "Choose Dark Mode Image…", action: #selector(pickDarkImage), keyEquivalent: "d")
    private let applyItem = NSMenuItem(title: "Create & Apply Wallpaper", action: #selector(applyWallpaper), keyEquivalent: "a")
    private let reapplyItem = NSMenuItem(title: "Apply Last Wallpaper to This Desktop", action: #selector(reapplyToCurrentDesktop), keyEquivalent: "r")
    private let revealItem = NSMenuItem(title: "Reveal Last .heic in Finder", action: #selector(revealInFinder), keyEquivalent: "")
    private let statusMessageItem = NSMenuItem(title: "Tip: Quit after applying for 0 MB RAM", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "circle.lefthalf.filled",
                accessibilityDescription: "Light/Dark Wallpaper"
            )
            button.toolTip = "Light/Dark Wallpaper"
        }

        buildMenu()
        restoreSavedSelections()
    }

    private func restoreSavedSelections() {
        let fm = FileManager.default
        if let path = defaults.string(forKey: lightURLKey), fm.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            lightURL = url
            lightStatusItem.title = "Light: \(url.lastPathComponent)"
            if let thumb = makeThumbnail(from: url, size: NSSize(width: 32, height: 20)) {
                chooseLightItem.image = thumb
            }
        }
        if let path = defaults.string(forKey: darkURLKey), fm.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            darkURL = url
            darkStatusItem.title = "Dark: \(url.lastPathComponent)"
            if let thumb = makeThumbnail(from: url, size: NSSize(width: 32, height: 20)) {
                chooseDarkItem.image = thumb
            }
        }
        if let path = defaults.string(forKey: lastOutputURLKey), fm.fileExists(atPath: path) {
            lastOutputURL = URL(fileURLWithPath: path)
            reapplyItem.isHidden = false
            revealItem.isHidden = false
        }
        updateApplyState()
    }

    private func buildMenu() {
        let menu = NSMenu()

        lightStatusItem.isEnabled = false
        darkStatusItem.isEnabled = false
        statusMessageItem.isEnabled = false

        menu.addItem(lightStatusItem)
        menu.addItem(darkStatusItem)
        menu.addItem(NSMenuItem.separator())

        chooseLightItem.target = self
        chooseLightItem.image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: "Light Mode")
        menu.addItem(chooseLightItem)

        chooseDarkItem.target = self
        chooseDarkItem.image = NSImage(systemSymbolName: "moon.stars", accessibilityDescription: "Dark Mode")
        menu.addItem(chooseDarkItem)

        menu.addItem(NSMenuItem.separator())

        applyItem.target = self
        applyItem.isEnabled = false
        menu.addItem(applyItem)

        reapplyItem.target = self
        reapplyItem.isHidden = true
        menu.addItem(reapplyItem)

        revealItem.target = self
        revealItem.isHidden = true
        menu.addItem(revealItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(statusMessageItem)
        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func openImagePanel(title: String) -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        return panel.runModal() == .OK ? panel.url : nil
    }

    @objc private func pickLightImage() {
        if let url = openImagePanel(title: "Choose Light Mode Wallpaper") {
            lightURL = url
            defaults.set(url.path, forKey: lightURLKey)
            lightStatusItem.title = "Light: \(url.lastPathComponent)"
            if let thumb = makeThumbnail(from: url, size: NSSize(width: 32, height: 20)) {
                chooseLightItem.image = thumb
            }
            updateApplyState()
            if darkURL != nil {
                applyWallpaper()
            }
        }
    }

    @objc private func pickDarkImage() {
        if let url = openImagePanel(title: "Choose Dark Mode Wallpaper") {
            darkURL = url
            defaults.set(url.path, forKey: darkURLKey)
            darkStatusItem.title = "Dark: \(url.lastPathComponent)"
            if let thumb = makeThumbnail(from: url, size: NSSize(width: 32, height: 20)) {
                chooseDarkItem.image = thumb
            }
            updateApplyState()
            if lightURL != nil {
                applyWallpaper()
            }
        }
    }

    private func makeThumbnail(from url: URL, size: NSSize) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let maxPixel = Int(max(size.width, size.height) * 2) // 2x Retina
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let image = NSImage(size: size)
        image.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).addClip()

        let srcW = CGFloat(cgThumb.width)
        let srcH = CGFloat(cgThumb.height)
        let scale = max(size.width / srcW, size.height / srcH)
        let drawW = srcW * scale
        let drawH = srcH * scale
        let drawRect = NSRect(
            x: (size.width - drawW) / 2,
            y: (size.height - drawH) / 2,
            width: drawW,
            height: drawH
        )
        NSImage(cgImage: cgThumb, size: NSSize(width: srcW, height: srcH)).draw(in: drawRect)
        image.unlockFocus()
        return image
    }

    private func updateApplyState() {
        applyItem.isEnabled = (lightURL != nil && darkURL != nil)
    }

    @objc private func applyWallpaper() {
        guard let lightURL, let darkURL else { return }

        do {
            let picturesDir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first!
            let outputDir = picturesDir.appendingPathComponent("LightDarkWallpapers", isDirectory: true)
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

            let timestamp = Int(Date().timeIntervalSince1970)
            let outputURL = outputDir.appendingPathComponent("Dynamic-\(timestamp).heic")

            try DynamicHEICBuilder.createLightDarkHEIC(
                lightURL: lightURL,
                darkURL: darkURL,
                outputURL: outputURL
            )

            let workspace = NSWorkspace.shared
            for screen in NSScreen.screens {
                try workspace.setDesktopImageURL(outputURL, for: screen, options: [:])
            }

            lastOutputURL = outputURL
            defaults.set(outputURL.path, forKey: lastOutputURLKey)
            reapplyItem.isHidden = false
            revealItem.isHidden = false
            statusMessageItem.title = "Applied! You can Quit now (0 MB RAM)"
        } catch {
            showAlert(title: "Failed to Create Wallpaper", message: error.localizedDescription)
        }
    }

    @objc private func reapplyToCurrentDesktop() {
        guard let lastOutputURL else { return }
        do {
            let workspace = NSWorkspace.shared
            for screen in NSScreen.screens {
                try workspace.setDesktopImageURL(lastOutputURL, for: screen, options: [:])
            }
            statusMessageItem.title = "Applied to this desktop!"
        } catch {
            showAlert(title: "Failed to Apply Wallpaper", message: error.localizedDescription)
        }
    }

    @objc private func revealInFinder() {
        guard let lastOutputURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([lastOutputURL])
    }

    private func showAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

// MARK: - Entry Point

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
