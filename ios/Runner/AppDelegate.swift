import UIKit
import StoreKit
import AppTrackingTransparency
import UnityAds
import CoreLocation
import MapKit
import Flutter
import AVFoundation
import MediaPlayer
import Photos
import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif


// Use magnetic north consistently. CLHeading.trueHeading may be -1 when
// the user chooses a city without authorizing GPS.
final class HuzurHeadingStream: NSObject, FlutterStreamHandler, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var sink: FlutterEventSink?

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        guard CLLocationManager.headingAvailable() else {
            events(FlutterError(code: "NO_COMPASS", message: nil, details: nil))
            return nil
        }
        sink = events
        manager.delegate = self
        manager.headingFilter = 0.4
        manager.startUpdatingHeading()
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        manager.stopUpdatingHeading()
        manager.delegate = nil
        sink = nil
        return nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        sink?([heading.magneticHeading, 0.0, heading.headingAccuracy])
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        sink?(FlutterError(code: "HEADING_UNAVAILABLE", message: nil, details: nil))
    }
}

class PhotoSaveCallbackTarget: NSObject {
    private let completion: (Bool) -> Void
    init(completion: @escaping (Bool) -> Void) { self.completion = completion; super.init() }
    @objc func image(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) { completion(error == nil) }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var activePhotoTarget: PhotoSaveCallbackTarget?
    private var mediaChannel: FlutterMethodChannel?
    private var nativeBridgeChannel: FlutterMethodChannel?
    private var cachedArtwork: MPMediaItemArtwork?
    private var remoteCommandsConfigured = false
    private var premiumStoreBusy = false



    func didInitializeImplicitFlutterEngine(
        _ engineBridge: FlutterImplicitEngineBridge
    ) {
        GeneratedPluginRegistrant.register(
            with: engineBridge.pluginRegistry
        )

        FlutterEventChannel(name: "huzur/heading", binaryMessenger: engineBridge.applicationRegistrar.messenger())
            .setStreamHandler(HuzurHeadingStream())
        let bridgeChannel = FlutterMethodChannel(name: "com.ilahi.tefekkur/native_bridge", binaryMessenger: engineBridge.applicationRegistrar.messenger())
        self.nativeBridgeChannel = bridgeChannel
        bridgeChannel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
            switch call.method {
            case "verifiedPremiumEntitlements":
                if #available(iOS 15.0, *) {
                    Task { @MainActor in
                        let products: Set<String> = [
                            "com.ilahi.tefekkur.monthly",
                            "com.ilahi.tefekkur.annual",
                            "com.ilahi.tefekkur.lifetime_access"
                        ]
                        var rows: [[String: Any]] = []
                        var unverified = false
                        for await verification in StoreKit.Transaction.currentEntitlements {
                            switch verification {
                            case .verified(let transaction):
                                guard products.contains(transaction.productID),
                                      transaction.revocationDate == nil,
                                      !transaction.isUpgraded else { continue }
                                let lifetime = transaction.productID == "com.ilahi.tefekkur.lifetime_access"
                                guard lifetime ? transaction.productType == .nonConsumable
                                    : transaction.productType == .autoRenewable else { continue }
                                var row: [String: Any] = [
                                    "productId": transaction.productID,
                                    "transactionId": String(transaction.id),
                                    "originalId": String(transaction.originalID)
                                ]
                                if let expiry = transaction.expirationDate {
                                    row["expiresAt"] = Int64(expiry.timeIntervalSince1970 * 1000)
                                    // StoreKit currentEntitlements also includes the billing grace period.
                                    row["gracePeriod"] = !lifetime && expiry <= Date()
                                } else if !lifetime {
                                    continue
                                }
                                rows.append(row)
                            case .unverified(let transaction, _):
                                if products.contains(transaction.productID) { unverified = true }
                            }
                        }
                        if rows.isEmpty && unverified {
                            result(FlutterError(code: "STOREKIT_UNVERIFIED", message: nil, details: nil))
                        } else {
                            result(rows)
                        }
                    }
                } else {
                    result(FlutterError(code: "STOREKIT_UNAVAILABLE", message: nil, details: nil))
                }
            case "purchasePremiumProduct":
                if #available(iOS 15.0, *) {
                    guard let self = self,
                          let args = call.arguments as? [String: Any],
                          let id = args["productId"] as? String,
                          ["com.ilahi.tefekkur.monthly", "com.ilahi.tefekkur.annual",
                           "com.ilahi.tefekkur.lifetime_access"].contains(id),
                          !self.premiumStoreBusy else {
                        result(FlutterError(code: "STOREKIT_BUSY_OR_INVALID", message: nil, details: nil))
                        return
                    }
                    self.premiumStoreBusy = true
                    Task { @MainActor in
                        defer { self.premiumStoreBusy = false }
                        do {
                            guard let product = try await StoreKit.Product.products(for: [id]).first,
                                  product.id == id else {
                                result(FlutterError(code: "STOREKIT_PRODUCT_NOT_FOUND", message: nil, details: nil))
                                return
                            }
                            let lifetime = id == "com.ilahi.tefekkur.lifetime_access"
                            guard lifetime ? product.type == .nonConsumable : product.type == .autoRenewable else {
                                result(FlutterError(code: "STOREKIT_PRODUCT_TYPE", message: nil, details: nil))
                                return
                            }
                            switch try await product.purchase() {
                            case .success(let verification):
                                guard case .verified(let transaction) = verification,
                                      ["com.ilahi.tefekkur.monthly", "com.ilahi.tefekkur.annual",
                                       "com.ilahi.tefekkur.lifetime_access"].contains(transaction.productID),
                                      transaction.revocationDate == nil else {
                                    result(FlutterError(code: "STOREKIT_UNVERIFIED", message: nil, details: nil))
                                    return
                                }
                                await transaction.finish()
                                result("success")
                            case .pending:
                                result("pending")
                            case .userCancelled:
                                result("cancelled")
                            @unknown default:
                                result(FlutterError(code: "STOREKIT_UNKNOWN_RESULT", message: nil, details: nil))
                            }
                        } catch {
                            result(FlutterError(code: "STOREKIT_PURCHASE_FAILED", message: nil, details: nil))
                        }
                    }
                } else {
                    result(FlutterError(code: "STOREKIT_UNAVAILABLE", message: nil, details: nil))
                }
            case "managePremiumSubscriptions":
                if #available(iOS 15.0, *) {
                    guard let self = self, !self.premiumStoreBusy,
                          let scene = UIApplication.shared.connectedScenes
                            .compactMap({ $0 as? UIWindowScene })
                            .first(where: { $0.activationState == .foregroundActive }) else {
                        result(FlutterError(code: "STOREKIT_BUSY_OR_INACTIVE", message: nil, details: nil))
                        return
                    }
                    self.premiumStoreBusy = true
                    Task { @MainActor in
                        defer { self.premiumStoreBusy = false }
                        do {
                            try await AppStore.showManageSubscriptions(in: scene)
                            result(true)
                        } catch {
                            result(FlutterError(code: "STOREKIT_MANAGE_FAILED", message: nil, details: nil))
                        }
                    }
                } else {
                    result(FlutterError(code: "STOREKIT_UNAVAILABLE", message: nil, details: nil))
                }
            case "syncPremiumPurchases":
                if #available(iOS 15.0, *) {
                    Task { @MainActor in
                        do {
                            try await AppStore.sync()
                            result(true)
                        } catch {
                            result(FlutterError(code: "STOREKIT_SYNC_FAILED", message: nil, details: nil))
                        }
                    }
                } else {
                    result(FlutterError(code: "STOREKIT_UNAVAILABLE", message: nil, details: nil))
                }
            case "enableHourlyLockScreenVerse":
                if let args = call.arguments as? [String: Any] {
                    let ar = args["arabic"] as? String ?? ""
                    let tr = args["translation"] as? String ?? ""
                    let rf = args["reference"] as? String ?? ""
                    let source = args["source"] as? String ?? "auto"
                    let offset = args["offset"] as? Int ?? 0
                    UserDefaults.standard.set(source, forKey: "hourly_source")
                    UserDefaults.standard.set(ar, forKey: "hourly_arabic")
                    UserDefaults.standard.set(tr, forKey: "hourly_translation")
                    UserDefaults.standard.set(rf, forKey: "hourly_reference")
                    if let sh = UserDefaults(suiteName: "group.com.ilahi.tefekkur") {
                        sh.set(source, forKey: "hourly_source")
                        sh.set(ar, forKey: "hourly_arabic")
                        sh.set(tr, forKey: "hourly_translation")
                        sh.set(rf, forKey: "hourly_reference")
                        if let order = args["order"] as? [Int] {
                            sh.set(order, forKey: "hourly_order")
                        }
                        sh.set(offset, forKey: "hourly_manual_offset")
                        sh.set(args["language"] as? String ?? "tr", forKey: "hourly_language")
                        sh.synchronize()
                    }
                    if #available(iOS 14.0, *) {
#if canImport(WidgetKit)
WidgetCenter.shared.reloadAllTimelines()
#endif
}
                }
                result(true)
            case "nearbyMosques":
                guard let args = call.arguments as? [String: Any],
                      let lat = args["lat"] as? Double, let lon = args["lon"] as? Double,
                      let query = args["query"] as? String else { result([]); return }
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                                     latitudinalMeters: 12000, longitudinalMeters: 12000)
                let search = MKLocalSearch(request: request)
                search.start { response, error in
                    if let error = error as? MKError, error.code == .placemarkNotFound {
                        result([])
                        return
                    }
                    guard let items = response?.mapItems else {
                        result(FlutterError(code: "MAP_SEARCH", message: nil, details: nil))
                        return
                    }
                    let rows: [[String: Any]] = items.map { item in
                        let point = item.placemark.coordinate
                        return ["lat": point.latitude, "lon": point.longitude, "name": item.name ?? query]
                    }
                    result(rows)
                }
            case "openMaps":
                guard let args = call.arguments as? [String: Any],
                      let raw = args["url"] as? String, let url = URL(string: raw),
                      url.scheme == "https", url.host == "maps.apple.com"
                else { result(false); return }
                UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
            case "configureContextualAds":
                // The Flutter wrapper exposes only the legacy metadata API.
                // Apply the current iOS SDK privacy controls before initialization.
                UnityAds.setUserConsent(false)
                UnityAds.setUserOptOut(true)
                UnityAds.setNonBehavioral(true)
                result(true)
            case "prepareRewardedAdAttribution":
                // Called only after the user explicitly chooses to watch a video.
                // A restricted or denied status never gates the reward.
                guard UIApplication.shared.applicationState == .active else {
                    result(false)
                    return
                }
                if #available(iOS 14, *), ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
                    ATTrackingManager.requestTrackingAuthorization { _ in
                        DispatchQueue.main.async { result(true) }
                    }
                } else {
                    result(true)
                }
            case "getLocalTimeZone":
                result(TimeZone.current.identifier)
            case "openExternalUrl":
                guard let args = call.arguments as? [String: Any],
                      let raw = args["url"] as? String,
                      let url = URL(string: raw), url.scheme == "https",
                      url.host == "egoshie.github.io" else { result(false); return }
                UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
            default: result(FlutterMethodNotImplemented)
            }
        }
        let mChannel = FlutterMethodChannel(name: "com.ilahi.tefekkur/media", binaryMessenger: engineBridge.applicationRegistrar.messenger())
        self.mediaChannel = mChannel
        setupRemoteTransportCommands()
        mChannel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
            guard let self = self else { result(false); return }
            switch call.method {
            case "updateNowPlaying":
                if let args = call.arguments as? [String: Any] { self.configureBackgroundAudioSession(); self.updateNowPlayingMetadata(args: args) }
                result(true)
            case "clearNowPlaying": MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; result(true)
            case "shareToInstagramStory":
                guard let args = call.arguments as? [String: Any],
                      let td = args["bytes"] as? FlutterStandardTypedData else { result(false); return }
                self.launchInstagramStory(imageData: td.data, result: result)
            case "shareToWhatsAppDirect":
                guard let args = call.arguments as? [String: Any],
                      let td = args["bytes"] as? FlutterStandardTypedData,
                      let img = UIImage(data: td.data) else { result(false); return }
                self.launchWhatsAppShare(image: img, text: args["text"] as? String ?? "", result: result)
            case "saveImageToGallery":
                guard let args = call.arguments as? [String: Any], let td = args["bytes"] as? FlutterStandardTypedData, let img = UIImage(data: td.data) else { result(false); return }
                self.savePhotoToLibrary(image: img, result: result)
            default: result(FlutterMethodNotImplemented)
            }
        }

    }

    override func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if #available(iOS 10.0, *) { UNUserNotificationCenter.current().delegate = self }
        configureBackgroundAudioSession()
        if #available(iOS 14.0, *) {
#if canImport(WidgetKit)
WidgetCenter.shared.reloadAllTimelines()
#endif
}
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
    private func configureBackgroundAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            UIApplication.shared.beginReceivingRemoteControlEvents()
        } catch {}
    }
    private func setupRemoteTransportCommands() {
        if remoteCommandsConfigured { return }
        remoteCommandsConfigured = true
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.playCommand.addTarget { [weak self] _ in self?.mediaChannel?.invokeMethod("remotePlay", arguments: nil); return .success }
        cc.pauseCommand.isEnabled = true
        cc.pauseCommand.addTarget { [weak self] _ in self?.mediaChannel?.invokeMethod("remotePause", arguments: nil); return .success }
        cc.nextTrackCommand.isEnabled = true
        cc.nextTrackCommand.addTarget { [weak self] _ in self?.mediaChannel?.invokeMethod("remoteNext", arguments: nil); return .success }
        cc.previousTrackCommand.isEnabled = true
        cc.previousTrackCommand.addTarget { [weak self] _ in self?.mediaChannel?.invokeMethod("remotePrev", arguments: nil); return .success }
    }
    private func updateNowPlayingMetadata(args: [String: Any]) {
        let title = args["title"] as? String ?? "Huzur"
        let artist = args["artist"] as? String ?? "Mishary Rashid Al-Afasy"
        let album = args["album"] as? String ?? "Huzur • İlahi Tilavet"
        let isPlaying = args["isPlaying"] as? Bool ?? true
        let dur = args["durationSeconds"] as? Double ?? 12.0
        let elp = args["elapsedSeconds"] as? Double ?? 0.0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: album,
            MPMediaItemPropertyPlaybackDuration: dur,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elp,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let artwork = getOrCreateHuzurArtwork() {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func getOrCreateHuzurArtwork() -> MPMediaItemArtwork? {
        if let existing = cachedArtwork { return existing }
        let size = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(red: 0.03, green: 0.14, blue: 0.19, alpha: 1.0).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.setStrokeColor(UIColor(red: 0.39, green: 1.0, blue: 0.85, alpha: 0.85).cgColor)
            cg.setLineWidth(10.0)
            cg.strokeEllipse(in: CGRect(x: 64, y: 64, width: 384, height: 384))
            cg.setFillColor(UIColor(red: 1.0, green: 0.88, blue: 0.51, alpha: 0.95).cgColor)
            cg.fillEllipse(in: CGRect(x: 156, y: 156, width: 200, height: 200))
            cg.setFillColor(UIColor(red: 0.03, green: 0.14, blue: 0.19, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: 192, y: 140, width: 185, height: 185))
        }
        let art = MPMediaItemArtwork(boundsSize: size) { _ in return img }
        cachedArtwork = art
        return art
    }
    private func savePhotoToLibrary(image: UIImage, result: @escaping FlutterResult) {
        let target = PhotoSaveCallbackTarget { [weak self] ok in DispatchQueue.main.async { self?.activePhotoTarget = nil; result(ok) } }
        self.activePhotoTarget = target
        UIImageWriteToSavedPhotosAlbum(image, target, #selector(PhotoSaveCallbackTarget.image(_:didFinishSavingWithError:contextInfo:)), nil)
    }

    private func launchInstagramStory(imageData: Data, result: @escaping FlutterResult) {
        guard let url = URL(string: "instagram-stories://share?source_application=com.ilahi.tefekkur") else { result(false); return }
        DispatchQueue.main.async {
            if UIApplication.shared.canOpenURL(url) {
                let pasteboardItems: [[String: Any]] = [[
                    "com.instagram.sharedSticker.backgroundImage": imageData,
                    "com.instagram.sharedSticker.backgroundTopColor": "#030B18",
                    "com.instagram.sharedSticker.backgroundBottomColor": "#0E3842"
                ]]
                let options: [UIPasteboard.OptionsKey: Any] = [.expirationDate: Date().addingTimeInterval(300)]
                UIPasteboard.general.setItems(pasteboardItems, options: options)
                UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
            } else {
                result(false)
            }
        }
    }

    private func launchWhatsAppShare(image: UIImage, text: String, result: @escaping FlutterResult) {
        DispatchQueue.main.async {
            UIPasteboard.general.image = image
            let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let waUrl = URL(string: "whatsapp://send?text=\(encoded)"), UIApplication.shared.canOpenURL(waUrl) {
                UIApplication.shared.open(waUrl, options: [:]) { ok in result(ok) }
            } else {
                result(false)
            }
        }
    }
}
