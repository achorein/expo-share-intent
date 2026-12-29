/*!
 * Native module created for Expo Share Intent (https://github.com/achorein/expo-share-intent)
 * author: achorein (https://github.com/achorein)
 * inspired by :
 *  - https://github.com/ajith-ab/react-native-receive-sharing-intent/blob/master/ios/ReceiveSharingIntent.swift
 */
import ExpoModulesCore
import Foundation
import Photos

public class ExpoShareIntentModule: Module {
    // Each module class must implement the definition function. The definition consists of components
    // that describes the module's functionality and behavior.
    // See https://docs.expo.dev/modules/module-api for more details about available components.
    public func definition() -> ModuleDefinition {
        // Sets the name of the module that JavaScript code will use to refer to the module. Takes a string as an argument.
        // Can be inferred from module's class name, but it's recommended to set it explicitly for clarity.
        // The module will be accessible from `requireNativeModule('ExpoShareIntentModule')` in JavaScript.
        Name("ExpoShareIntentModule")

        Events("onChange", "onStateChange", "onError")

        // Defines a JavaScript function that always returns a Promise and whose native code
        // is by default dispatched on the different thread than the JavaScript runtime runs on.
        AsyncFunction("getShareIntent") { (url: String) in
            let fileUrl = URL(string: url)
            let json = handleUrl(url: fileUrl)
            if json != "error" && json != "empty" {
                self.sendEvent(
                    "onChange",
                    [
                        "value": json
                    ])
            }
        }

        Function("clearShareIntent") { (sharedKey: String) in
            let appGroupIdentifier = self.getAppGroupIdentifier()
            let userDefaults = UserDefaults(suiteName: appGroupIdentifier)
            userDefaults?.set(nil, forKey: sharedKey)
            userDefaults?.synchronize()
        }

        Function("hasShareIntent") { (key: String) in
            // for Android only
            return false
        }
    }

    private var initialMedia: [SharedMediaFile]? = nil
    private var latestMedia: [SharedMediaFile]? = nil

    private var initialText: String? = nil
    private var latestText: String? = nil

    private func handleUrl(url: URL?) -> String? {
        let appGroupIdentifier = self.getAppGroupIdentifier()
        NSLog("%@", "HandleUrl \(String(describing: url)) \(String(describing: appGroupIdentifier))")
        if let url = url {
            let userDefaults = UserDefaults(suiteName: appGroupIdentifier)
            if let type = url.fragment, ["media", "file", "weburl", "text"].contains(type) {
                if let key = url.host?.components(separatedBy: "=").last {
                    if let data = userDefaults?.object(forKey: key) as? Data,
                        let content = decodeContent(data: data)
                    {
                        let files: [SharedMediaFile] = content.files.compactMap {
                            (file: SharedMediaFile) -> SharedMediaFile? in
                            guard let path = getAbsolutePath(for: file.path) else { return nil }
                            file.path = path
                            if let thumbnail = file.thumbnail {
                                file.thumbnail = getAbsolutePath(for: thumbnail)
                            }
                            return file
                        }
                        // Several contents can be shared together (ex: a photo with a caption or a link)
                        return try? ShareIntentContent(
                            files: files.isEmpty ? nil : files,
                            weburls: content.weburls.isEmpty ? nil : content.weburls,
                            text: content.texts.isEmpty
                                ? nil : content.texts.joined(separator: ","),
                            type: type
                        ).toJSON()
                    } else {
                        return "empty"
                    }
                }
            } else {
                // A url without fragment (e.g. `myapp://dataUrl=foo` opened from a web page) must not crash the app
                guard let fragment = url.fragment else {
                    self.sendEvent(
                        "onError",
                        [
                            "value": "Missing share type in url \(url.absoluteString)"
                        ])
                    return "error"
                }
                latestText = url.absoluteString
                let optionalString = latestText
                // now unwrap it
                if let unwrapwebUrl = optionalString {
                    return try? ShareIntentText(text: unwrapwebUrl, type: fragment).toJSON()
                } else {
                    return "empty"
                }
            }
            self.sendEvent(
                "onError",
                [
                    "value": "file type is Invalid \(url.fragment ?? "nil")"
                ])
            return "error"
        }
        self.sendEvent(
            "onError",
            [
                "value":
                    "Cannot retreive appGroupIdentifier. Please check your share extention iosAppGroupIdentifier. `\(String(describing: appGroupIdentifier))`"
            ])
        return "error"
    }

    private func getAppGroupIdentifier() -> String? {
        let appGroupIdentifier: String? =
            Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier")
            as? String
        if appGroupIdentifier == nil {
            self.sendEvent(
                "onError",
                [
                    "value":
                        "appGroupIdentifier is nil `\(String(describing: appGroupIdentifier))`"
                ])
        }
        return appGroupIdentifier
    }

    private func getAbsolutePath(for identifier: String) -> String? {
        if identifier.starts(with: "file://") || identifier.starts(with: "/var/mobile/Media")
            || identifier.starts(with: "/private/var/mobile")
        {
            return identifier
        }
        let phAsset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: .none)
            .firstObject
        if phAsset == nil {
            return nil
        }
        return getImageURL(for: phAsset!)
    }

    private func getImageURL(for asset: PHAsset) -> String? {
        var url: String? = nil
        let semaphore = DispatchSemaphore(value: 0)
        let options2 = PHContentEditingInputRequestOptions()
        options2.isNetworkAccessAllowed = true
        asset.requestContentEditingInput(with: options2) { (input, info) in
            url = input?.fullSizeImageURL?.path
            semaphore.signal()
        }
        semaphore.wait()
        return url
    }

    // Return nil instead of crashing when the payload was not saved by the current share extension
    private func decodeContent(data: Data) -> SharedContent? {
        return try? JSONDecoder().decode(SharedContent.self, from: data)
    }

    // Payload saved by ShareExtensionViewController.swift, keep both in sync
    struct SharedContent: Codable {
        var files: [SharedMediaFile]
        var weburls: [WebUrl]
        var texts: [String]
    }

    struct ShareIntentContent: Codable {
        let files: [SharedMediaFile]?
        let weburls: [WebUrl]?
        let text: String?
        let type: String  // media / file / weburl / text
    }

    struct ShareIntentText: Codable {
        let text: String
        let type: String  // text / weburl
    }

    class WebUrl: Codable {
        var url: String
        var meta: String

        init(url: String, meta: String) {
            self.url = url
            self.meta = meta
        }
    }

    class SharedMediaFile: Codable {
        var path: String  // can be image, video or url path
        var thumbnail: String?  // video thumbnail
        var fileName: String  // uuid + extension
        var fileSize: Int?
        var width: Int?  // for image
        var height: Int?  // for image
        var duration: Double?  // video duration in milliseconds
        var mimeType: String
        var type: SharedMediaType

        init(
            path: String, thumbnail: String?, fileName: String, fileSize: Int?, width: Int?,
            height: Int?, duration: Double?, mimeType: String, type: SharedMediaType
        ) {
            self.path = path
            self.thumbnail = thumbnail
            self.fileName = fileName
            self.fileSize = fileSize
            self.width = width
            self.height = height
            self.duration = duration
            self.mimeType = mimeType
            self.type = type
        }
    }

    enum SharedMediaType: Int, Codable {
        case image
        case video
        case file
    }

    @objc
    static func requiresMainQueueSetup() -> Bool {
        return true
    }
}

extension Encodable {
    func toJSON() throws -> String? {
        let jsonData = try? JSONEncoder().encode(self)
        let jsonString = String(data: jsonData!, encoding: .utf8)
        return jsonString
    }
}
