import UIKit
import LocalAuthentication
import ImageIO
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
    @objc func image(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer?) { completion(error == nil) }
}

// One StoreKit bridge for product metadata, purchasing and verified transactions.
@MainActor
private final class PremiumStore {
    private let lifetime = "com.ilahi.tefekkur.lifetime_access"
    private let subscriptions: Set<String> = [
        "com.ilahi.tefekkur.monthly", "com.ilahi.tefekkur.annual"
    ]
    private let channel: FlutterMethodChannel
    private var listener: Task<Void, Never>?
    private var replay: Task<Void, Never>?
    private var finishing = Set<UInt64>()
    private var interactive: UUID?

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        listener = Task { [weak self] in
            for await event in StoreKit.Transaction.updates {
                guard !Task.isCancelled else { break }
                await self?.process(event)
            }
        }
        replay = Task { [weak self] in
            for await event in StoreKit.Transaction.unfinished {
                guard !Task.isCancelled else { break }
                await self?.process(event)
            }
        }
    }

    deinit {
        listener?.cancel()
        replay?.cancel()
    }

    private func matches(_ id: String, _ type: StoreKit.Product.ProductType) -> Bool {
        id == lifetime ? type == .nonConsumable : subscriptions.contains(id) && type == .autoRenewable
    }

    private func process(_ event: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let tx) = event, matches(tx.productID, tx.productType),
              finishing.insert(tx.id).inserted else { return }
        defer { finishing.remove(tx.id) }
        // Refunds and upgrades also invalidate the snapshot. An event never grants access.
        channel.invokeMethod("premiumEntitlementsChanged", arguments: nil)
        await tx.finish()
    }

    private static func verifiedStore(_ signed: String) -> String? {
        let parts = signed.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var segment = String(parts[1]).replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        segment += String(repeating:"=", count:(4-segment.count%4)%4)
        guard let data = Data(base64Encoded:segment),
              let value = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let environment = value["environment"] as? String,
              ["Sandbox","Production"].contains(environment) else { return nil }
        return environment
    }

    private func entitlements(proof: Bool) async throws -> Any {
        var rows: [[String: Any]] = []
        var unverified = false
        for await verification in StoreKit.Transaction.currentEntitlements {
            try Task.checkCancellation()
            switch verification {
            case .verified(let tx):
                guard matches(tx.productID, tx.productType), tx.revocationDate == nil,
                      !tx.isUpgraded, tx.purchaseDate <= Date() else { continue }
                var row: [String: Any] = [
                    "verified": true, "productId": tx.productID, "transactionId": String(tx.id),
                    "originalId": String(tx.originalID),
                    "purchasedAt": Int64(tx.purchaseDate.timeIntervalSince1970 * 1000)
                ]
                if tx.productID != lifetime {
                    guard let expiry = tx.expirationDate else { continue }
                    row["expiresAt"] = Int64(expiry.timeIntervalSince1970 * 1000)
                    if expiry <= Date() {
                        guard let status = await tx.subscriptionStatus,
                              status.state == .inGracePeriod,
                              case .verified(let current) = status.transaction,
                              current.id == tx.id, current.revocationDate == nil, !current.isUpgraded,
                              case .verified(let renewal) = status.renewalInfo,
                              let end = renewal.gracePeriodExpirationDate, end > Date() else { continue }
                        row["gracePeriod"] = true
                        row["graceExpiresAt"] = Int64(end.timeIntervalSince1970 * 1000)
                    }
                }
                if #available(iOS 16.0, *) {
                    row["storeEnvironment"] = tx.environment.rawValue
                } else if let json = try? JSONSerialization.jsonObject(with: tx.jsonRepresentation),
                          let fields = json as? [String: Any],
                          let environment = fields["environment"] as? String {
                    // iOS 15 has no typed environment property. Read only the
                    // representation of the transaction verified above.
                    row["storeEnvironment"] = environment
                } else if let environment = Self.verifiedStore(verification.jwsRepresentation) {
                    row["storeEnvironment"] = environment
                }
                if proof {
                    row["signedTransaction"] = verification.jwsRepresentation
                    row["hasAppAccountToken"] = tx.appAccountToken != nil
                    if let token = tx.appAccountToken { row["accountToken"] = token.uuidString }
                }
                rows.append(row)
            case .unverified(let tx, _):
                if subscriptions.contains(tx.productID) || tx.productID == lifetime { unverified = true }
            }
        }
        if rows.isEmpty && unverified { return failure("UNVERIFIED") }
        return rows
    }

    private func failure(_ code: String) -> FlutterError {
        FlutterError(code: "STOREKIT_" + code, message: nil, details: nil)
    }

    // A purchase restriction must not prevent displaying Apple's local prices.
    private func catalog() async throws -> Any {
        let before = await Storefront.current
        let products = try await StoreKit.Product.products(for: subscriptions.union([lifetime]))
        try Task.checkCancellation()
        let storefront = await Storefront.current
        guard before?.id == storefront?.id else { return failure("STOREFRONT_CHANGED") }
        let rows: [[String: String]] = products.compactMap { item in
            guard matches(item.id, item.type), !item.displayPrice.isEmpty else { return nil }
            let format = item.priceFormatStyle
            return [
                "id": item.id, "displayName": item.displayName,
                "description": item.description, "displayPrice": item.displayPrice,
                "currencyCode": format.currencyCode,
                "currencySymbol": format.locale.currencySymbol ?? format.currencyCode,
                "locale": format.locale.identifier
            ]
        }
        return ["products": rows, "storefront": storefront?.countryCode ?? "",
                "canMakePayments": AppStore.canMakePayments] as [String: Any]
    }

    private func perform(_ method: String, _ args: [String: Any]) async throws -> Any {
        switch method {
        case "premiumProductCatalog":
            return try await catalog()
        case "verifiedPremiumEntitlements":
            return try await entitlements(proof: args["includeProof"] as? Bool == true)
        case "syncPremiumPurchases":
            try await AppStore.sync()
            return true
        case "managePremiumSubscriptions":
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else {
                return failure("INACTIVE")
            }
            try await AppStore.showManageSubscriptions(in: scene)
            return true
        case "purchasePremiumProduct":
            guard AppStore.canMakePayments else { return failure("PAYMENTS_UNAVAILABLE") }
            guard let id = args["productId"] as? String, id == lifetime || subscriptions.contains(id),
                  let product = try await StoreKit.Product.products(for: [id]).first,
                  product.id == id, matches(id, product.type) else { return failure("PRODUCT") }
            try Task.checkCancellation()
            guard UIApplication.shared.applicationState == .active else { return failure("INACTIVE") }
            guard let raw = args["accountToken"] as? String, let token = UUID(uuidString: raw) else {
                return failure("ACCOUNT_TOKEN_REQUIRED")
            }
            let purchase = try await product.purchase(options: [.appAccountToken(token)])
            switch purchase {
            case .success(let verification):
                guard case .verified(let tx) = verification, tx.productID == id,
                      matches(id, tx.productType), tx.revocationDate == nil, !tx.isUpgraded else {
                    return failure("UNVERIFIED")
                }
                await process(verification)
                return "success"
            case .pending: return "pending"
            case .userCancelled: return "cancelled"
            @unknown default: return failure("UNKNOWN_RESULT")
            }
        default: return FlutterMethodNotImplemented
        }
    }

    // MainActor serializes completion, including a late result after the watchdog.
    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let readOnly = call.method == "verifiedPremiumEntitlements" || call.method == "premiumProductCatalog"
        let id = UUID()
        if !readOnly {
            guard interactive == nil else { result(failure("BUSY")); return }
            interactive = id
        }
        var reply: FlutterResult? = result
        func complete(_ value: Any) {
            guard let callback = reply else { return }
            reply = nil
            if interactive == id { interactive = nil }
            callback(value)
        }
        let worker = Task {
            do {
                let value = try await perform(call.method, call.arguments as? [String: Any] ?? [:])
                complete(value)
            } catch {
                complete(failure("FAILED"))
            }
        }
        let watchdog = Task {
            let seconds: UInt64 = readOnly ? 13 : (call.method == "syncPremiumPurchases" ? 115 : 175)
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
            worker.cancel()
            complete(failure("TIMEOUT"))
        }
        Task {
            await worker.value
            watchdog.cancel()
        }
    }
}

// A timed-out request must not release a later user's video. Use a single
// ad object for both stages, with a one-shot Flutter reply for each stage.
private final class RewardRequest: NSObject, UADSRewardedShowDelegate {
    private let placement = "BP_Rewarded_iOS"
    private let loading: Bool
    private let video: UADSRewardedAd?
    var onPresentation: ((String) -> Void)?
    private var pinToken: String?
    private var didStart = false
    private var reply: ((String, UADSRewardedAd?) -> Void)?
    private var timeout: DispatchWorkItem?

    init(loading: Bool, video: UADSRewardedAd?, reply: @escaping (String, UADSRewardedAd?) -> Void) {
        self.loading = loading
        self.video = video
        self.reply = reply
    }

    func run(_ argument: Any?, pinRequest: Bool) {
        let pin = argument as? [String: String]
        // A normal show always gets a fresh configuration without a server ID.
        let token = pinRequest ? pin?["token"] : nil
        let validPin = !loading && pin?["placement"] == placement &&
            pin?.count == 2 &&
            token?.range(of: "^[a-f0-9]{48}$", options: .regularExpression) != nil
        guard (pinRequest ? validPin : argument as? String == placement),
              UIApplication.shared.applicationState == .active else {
            finish("inactive")
            return
        }
        let timer = DispatchWorkItem { [weak self] in self?.finish("timeout") }
        timeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + (loading ? 20 : 180), execute: timer)
        if loading {
            let config = UADSLoadConfigurationBuilder(placementId: placement).build()
            UADSRewardedAd.load(config) { [weak self] loaded, error in
                if let error = error {
                    self?.finish("error_\(error.code)")
                } else if let loaded = loaded {
                    self?.finish("loaded", ad: loaded)
                } else {
                    self?.finish("noFill")
                }
            }
            return
        }
        guard let video = video else { finish("notReady"); return }
        guard let host = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .filter({ $0.activationState == .foregroundActive })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow })?.rootViewController,
            host.presentedViewController == nil else {
            finish("inactive")
            return
        }
        let builder = UADSShowConfigurationBuilder().with(viewController: host)
        let config = token.map { builder.with(customRewardString: $0).build() } ?? builder.build()
        pinToken = token
        video.show(config, delegate: self)
    }

    private func finish(_ code: String, ad: UADSRewardedAd? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let send = self.reply else { return }
            self.reply = nil
            self.timeout?.cancel()
            self.timeout = nil
            send(code, ad)
        }
    }

    func showDidComplete(_ unityAd: UADSRewardedAd, with finishState: UADSShowFinishState) {
        guard !loading, let video = video, unityAd === video else { finish("placement"); return }
        finish(finishState == .completed ? "earned" : "skipped")
    }
    func showDidFail(_ unityAd: UADSRewardedAd, error: UnityAdsError) {
        if didStart && pinToken != nil { finish("startedFailure"); return }
        finish("error_\(error.code)")
    }
    // A reward notification alone is not a completed video. Only the
    // terminal completed state above may issue the single Flutter credit.
    func showDidReceiveReward(_ unityAd: UADSRewardedAd) {}
    func showDidStart(_ unityAd: UADSRewardedAd) {
        guard !loading, let video = video, unityAd === video, !didStart else { return }
        didStart = true
        if let token = pinToken { onPresentation?(token) }
    }
    func showDidClick(_ unityAd: UADSRewardedAd) {}
}

// Decoding and encoding run off the UI thread. Redrawing into a fresh RGB
// bitmap removes GPS, EXIF, embedded previews and source color profiles.
enum AssistantImage {
    static func prepare(_ input: Data) -> Data? {
        guard !input.isEmpty, input.count <= 15 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(input as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let type = CGImageSourceGetType(source),
              ["public.jpeg", "public.png", "public.heic", "public.heif", "org.webmproject.webp"].contains(type as String),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int,
              let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 64000000 / h else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2560,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        let bytes = NSMutableData()
        guard let output = context.makeImage(),
              let target = CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, output, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
        guard CGImageDestinationFinalize(target), bytes.length <= 15 * 1024 * 1024 else { return nil }
        return bytes as Data
    }
}

// One non-interactive UIKit surface for the floating dock only. Flutter owns
// all controls, accessibility labels and hit testing on top of the material.
@available(iOS 26.0, *)
private final class HuzurCapsuleView: UIVisualEffectView {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(bounds.height, bounds.width) / 2
    }
}

@available(iOS 26.0, *)
private final class HuzurDockMaterial: NSObject, FlutterPlatformView {
    private let glass = HuzurCapsuleView(effect: UIGlassEffect(style: .regular))
    init(frame: CGRect) {
        super.init()
        glass.frame = frame
        glass.overrideUserInterfaceStyle = .dark
        glass.isUserInteractionEnabled = false
        glass.accessibilityElementsHidden = true
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
    }
    func view() -> UIView { glass }
}

@available(iOS 26.0, *)
private final class HuzurDockFactory: NSObject, FlutterPlatformViewFactory {
    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
                arguments args: Any?) -> FlutterPlatformView {
        HuzurDockMaterial(frame: frame)
    }
}

private final class GlassSettingsStream: NSObject, FlutterStreamHandler {
    private var observer: NSObjectProtocol?
    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        stop()
        let publish = {
            let native: Bool
            if #available(iOS 26.0, *) { native = true } else { native = false }
            events(["native": native, "reduce": UIAccessibility.isReduceTransparencyEnabled])
        }
        publish()
        observer = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            object: nil, queue: .main) { _ in publish() }
        return nil
    }
    private func stop() {
        if let token = observer { NotificationCenter.default.removeObserver(token) }
        observer = nil
    }
    func onCancel(withArguments arguments: Any?) -> FlutterError? { stop(); return nil }
    deinit { stop() }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var activePhotoTarget: PhotoSaveCallbackTarget?
    private var mediaChannel: FlutterMethodChannel?
    private var nativeBridgeChannel: FlutterMethodChannel?
    private var cachedArtwork: MPMediaItemArtwork?
    private var remoteCommandsConfigured = false
    private var rewardRequest: RewardRequest?
    private var loadedReward: UADSRewardedAd?
    private var premiumStore: PremiumStore?



    func didInitializeImplicitFlutterEngine(
        _ engineBridge: FlutterImplicitEngineBridge
    ) {
        GeneratedPluginRegistrant.register(
            with: engineBridge.pluginRegistry
        )

        if #available(iOS 26.0, *) {
            engineBridge.applicationRegistrar.register(HuzurDockFactory(), withId: "huzur/dock")
        }
        FlutterEventChannel(name: "huzur/glass", binaryMessenger: engineBridge.applicationRegistrar.messenger())
            .setStreamHandler(GlassSettingsStream())
        FlutterEventChannel(name: "huzur/heading", binaryMessenger: engineBridge.applicationRegistrar.messenger())
            .setStreamHandler(HuzurHeadingStream())
        let pinEvents = FlutterMethodChannel(name: "com.ilahi.tefekkur/pin_presentation", binaryMessenger: engineBridge.applicationRegistrar.messenger())
        let bridgeChannel = FlutterMethodChannel(name: "com.ilahi.tefekkur/native_bridge", binaryMessenger: engineBridge.applicationRegistrar.messenger())
        self.nativeBridgeChannel = bridgeChannel
        premiumStore = PremiumStore(channel: bridgeChannel)
        bridgeChannel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
            switch call.method {
            case "premiumProductCatalog", "verifiedPremiumEntitlements", "purchasePremiumProduct",
                 "managePremiumSubscriptions", "syncPremiumPurchases":
                guard let store = self?.premiumStore else {
                    result(FlutterError(code: "STOREKIT_UNAVAILABLE", message: nil, details: nil))
                    return
                }
                store.handle(call, result: result)
            case "confirmAccountSwitch":
                let check = LAContext()
                let reason = (call.arguments as? String) ?? "Huzur"
                guard check.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
                    result(false)
                    return
                }
                check.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
                    DispatchQueue.main.async { result(ok) }
                }
            case "widget208Times", "widget208Language":
                guard let group = UserDefaults(suiteName:"group.com.ilahi.tefekkur") else {
                    result(false)
                    return
                }
                if call.method == "widget208Times",
                   let days = call.arguments as? [String:[Int]], days.count <= 31,
                   days.allSatisfy({ $0.key.count == 8 && $0.value.count == 6 }) {
                    group.set(days, forKey:"widget208_times")
                    group.set(TimeZone.autoupdatingCurrent.identifier, forKey:"widget208_zone")
                    WidgetCenter.shared.reloadTimelines(ofKind:"HuzurTimes208")
                } else if call.method == "widget208Language",
                          let code = call.arguments as? String, ["tr","en","ar"].contains(code) {
                    if group.string(forKey:"hourly_language") != code {
                        group.set(code, forKey:"hourly_language")
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                } else { result(false); return }
                result(true)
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
                    guard let sh = UserDefaults(suiteName: "group.com.ilahi.tefekkur") else {
                        result(false)
                        return
                    }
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
#if canImport(WidgetKit)
                    WidgetCenter.shared.reloadAllTimelines()
#endif
                    result(true)
                } else {
                    result(false)
                }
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
            case "isPinPilotReceipt":
                // Visibility only. No purchase or reward is granted here.
                if Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" {
                    result(true)
                } else if #available(iOS 16.0, *) {
                    Task { @MainActor in
                        do {
                            let receipt = try await AppTransaction.shared
                            if case .verified(let app) = receipt {
                                result(app.environment == .sandbox)
                            } else {
                                result(false)
                            }
                        } catch {
                            result(false)
                        }
                    }
                } else {
                    result(false)
                }
            case "loadRewarded", "showRewarded", "showRewardedPin":
                guard let self = self, self.rewardRequest == nil else { result("busy"); return }
                let loading = call.method == "loadRewarded"
                let video = loading ? nil : self.loadedReward
                self.loadedReward = nil
                let request = RewardRequest(loading: loading, video: video) { [weak self] value, loaded in
                    self?.rewardRequest = nil
                    if let loaded = loaded {
                        self?.loadedReward = loaded
                        // A preference, account or entitlement change may cancel
                        // presentation in Dart. Release an abandoned video.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self, weak loaded] in
                            if let loaded = loaded, self?.loadedReward === loaded {
                                self?.loadedReward = nil
                            }
                        }
                    }
                    result(value)
                }
                request.onPresentation = { token in
                    DispatchQueue.main.async { pinEvents.invokeMethod("started", arguments: token) }
                }
                self.rewardRequest = request
                request.run(call.arguments, pinRequest: call.method == "showRewardedPin")
            case "reportRewarded":
                var mail = URLComponents()
                mail.scheme = "mailto"
                mail.path = "huzurapp@outlook.com"
                mail.queryItems = [URLQueryItem(name: "subject", value: "Huzur | Unity Ads | BP_Rewarded_iOS")]
                guard let url = mail.url else { result(false); return }
                UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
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
            case "prepareAssistantImage":
                guard let bytes = call.arguments as? FlutterStandardTypedData else { result(nil); return }
                let input = bytes.data
                DispatchQueue.global(qos: .userInitiated).async {
                    let output = autoreleasepool { AssistantImage.prepare(input) }
                    DispatchQueue.main.async {
                        result(output.map { FlutterStandardTypedData(bytes: $0) })
                    }
                }
            case "openWikiRevision":
                guard let args = call.arguments as? [String: Any],
                      let lang = args["lang"] as? String, ["tr", "en", "ar"].contains(lang),
                      let page = args["page"] as? Int, page > 0,
                      let revision = args["revision"] as? Int, revision > 0,
                      let url = URL(string: "https://\(lang).wikipedia.org/w/index.php?curid=\(page)&oldid=\(revision)") else {
                    result(false)
                    return
                }
                UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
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
                guard let args = call.arguments as? [String: Any] else { result(false); return }
                self.updateNowPlayingMetadata(args: args)
                result(true)
            case "clearNowPlaying":
                self.configureTransport(active: false)
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                result(true)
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
        if #available(iOS 14.0, *) {
#if canImport(WidgetKit)
        for name in [UIApplication.significantTimeChangeNotification,
                     NSNotification.Name.NSSystemTimeZoneDidChange, NSNotification.Name.NSCalendarDayChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshWidgetClock(_:)), name:name, object:nil)
        }
        WidgetCenter.shared.reloadAllTimelines()
#endif
        }
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
    @objc private func refreshWidgetClock(_ note: Notification) {
#if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: "HuzurTimes208")
#endif
    }
    // audio_session / just_audio own AVAudioSession activation and interruptions.
    // Updating metadata must not resume audio during a call or on launch.
    private func configureTransport(active: Bool, full: Bool = false,
                                    hasNext: Bool = false, seekable: Bool = false) {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = active
        cc.pauseCommand.isEnabled = active
        cc.togglePlayPauseCommand.isEnabled = active
        cc.stopCommand.isEnabled = active
        cc.nextTrackCommand.isEnabled = active && !full && hasNext
        cc.previousTrackCommand.isEnabled = active && !full
        cc.skipForwardCommand.isEnabled = active && full && seekable
        cc.skipBackwardCommand.isEnabled = active && full && seekable
        cc.changePlaybackPositionCommand.isEnabled = active && seekable
    }

    private func setupRemoteTransportCommands() {
        if remoteCommandsConfigured { return }
        remoteCommandsConfigured = true
        let cc = MPRemoteCommandCenter.shared()
        cc.skipBackwardCommand.preferredIntervals = [15]
        cc.skipForwardCommand.preferredIntervals = [15]
        configureTransport(active: false)
        func connect(_ command: MPRemoteCommand, _ method: String) {
            command.addTarget { [weak self] _ in
                DispatchQueue.main.async {
                    self?.mediaChannel?.invokeMethod(method, arguments: nil)
                }
                return .success
            }
        }
        connect(cc.playCommand, "remotePlay")
        connect(cc.pauseCommand, "remotePause")
        connect(cc.togglePlayPauseCommand, "remoteToggle")
        connect(cc.stopCommand, "remoteStop")
        connect(cc.nextTrackCommand, "remoteNext")
        connect(cc.previousTrackCommand, "remotePrev")
        connect(cc.skipForwardCommand, "remoteNext")
        connect(cc.skipBackwardCommand, "remotePrev")
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let seek = event as? MPChangePlaybackPositionCommandEvent,
                  seek.positionTime.isFinite else { return .commandFailed }
            let seconds = seek.positionTime
            DispatchQueue.main.async {
                self?.mediaChannel?.invokeMethod("remoteSeek", arguments: seconds)
            }
            return .success
        }
    }

    private func updateNowPlayingMetadata(args: [String: Any]) {
        let duration = args["durationSeconds"] as? Double ?? 0
        let elapsed = args["elapsedSeconds"] as? Double ?? 0
        let rate = args["rate"] as? Double ?? 1
        let playing = args["isPlaying"] as? Bool ?? false
        configureTransport(active: true, full: args["fullSurah"] as? Bool ?? true,
                           hasNext: args["hasNext"] as? Bool ?? false, seekable: duration > 0)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: args["title"] as? String ?? "Huzur",
            MPMediaItemPropertyArtist: args["artist"] as? String ?? "Mishary Rashid Al-Afasy",
            MPMediaItemPropertyAlbumTitle: args["album"] as? String ?? "Huzur",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, elapsed),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: rate,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? rate : 0.0
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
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
        guard activePhotoTarget == nil else { result(false); return }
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
