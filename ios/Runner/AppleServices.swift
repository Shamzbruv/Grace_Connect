import Flutter
import Security
import StoreKit
import UIKit

// Secrets stay in the host keychain and are never shared with WidgetKit.
final class AppleServices {
  private var channel: FlutterMethodChannel?
  private let keys = Set(["session", "push_unregister_secret_v2", "push_registered_token_v2"])
  private var busy = false
  private var listener: Task<Void, Never>?

  func register(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "love.graceconnect/apple", binaryMessenger: messenger)
    channel = bridge
    bridge.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      let args = call.arguments as? [String: String] ?? [:]
      if call.method.hasPrefix("keychain.") {
        self.keychain(call.method, args, result)
      } else {
        Task { @MainActor in await self.store(call.method, args, result) }
      }
    }
  }

  private func keychain(_ method: String, _ args: [String: String], _ result: FlutterResult) {
    guard let key = args["key"], keys.contains(key), let bundle = Bundle.main.bundleIdentifier else {
      result(FlutterMethodNotImplemented); return
    }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
      kSecAttrService as String: bundle + ".private", kSecAttrSynchronizable as String: false
    ]
    var status: OSStatus
    var output: CFTypeRef?
    switch method {
    case "keychain.read":
      var read = query
      read[kSecReturnData as String] = true
      read[kSecMatchLimit as String] = kSecMatchLimitOne
      status = SecItemCopyMatching(read as CFDictionary, &output)
      if status == errSecItemNotFound { result(nil); return }
    case "keychain.write":
      guard let value = args["value"], !value.isEmpty else {
        result(FlutterError(code: "storage", message: "Missing value", details: nil)); return
      }
      let changes: [String: Any] = [
        kSecValueData as String: Data(value.utf8),
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      ]
      status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
      if status == errSecItemNotFound {
        status = SecItemAdd(query.merging(changes) { _, new in new } as CFDictionary, nil)
      }
    case "keychain.delete":
      status = SecItemDelete(query as CFDictionary)
      if status == errSecItemNotFound { status = errSecSuccess }
    default: result(FlutterMethodNotImplemented); return
    }
    guard status == errSecSuccess else {
      result(FlutterError(code: "storage", message: "Device storage unavailable", details: status)); return
    }
    result((output as? Data).flatMap { String(data: $0, encoding: .utf8) })
  }

  private let tiers = ["0_50", "51_100", "101_150", "151_200", "201_300", "301_400",
                       "401_500", "501_700", "701_900", "901_1000"]
  private func products(_ tier: String) -> [String] {
    guard let index = tiers.firstIndex(of: tier) else { return [] }
    return (index < 5 ? ["monthly", "quarterly", "annual"] : ["monthly", "quarterly"]).map {
      "love.graceconnect.tier_" + tier + "." + $0
    }
  }

  @MainActor private func store(_ method: String, _ args: [String: String], _ result: @escaping FlutterResult) async {
    // The shipping application is a read-only companion. Only a deliberate
    // debug build using Xcode or sandbox StoreKit can enter this path.
    #if DEBUG && GRACE_STOREKIT_SANDBOX
    do {
      let ids = products(args["tier"] ?? "")
      let fail = FlutterError(code: "store", message: "StoreKit verification required", details: nil)
      if method == "manage" {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene})
          .first(where: { $0.activationState == .foregroundActive }) else { result(fail); return }
        try await AppStore.showManageSubscriptions(in: scene)
        result(nil); return
      }
      func matchesPeriod(_ id: String, _ subscription: Product.SubscriptionInfo) -> Bool {
        let period = subscription.subscriptionPeriod
        return period.unit == (id.hasSuffix(".annual") ? .year : .month)
          && period.value == (id.hasSuffix(".quarterly") ? 3 : 1)
      }
      if method == "catalog" {
        if listener == nil {
          listener = Task { [weak self] in
            for await item in Transaction.updates {
              guard case .verified(let tx) = item, tx.productID.hasPrefix("love.graceconnect.tier_") else { continue }
              self?.channel?.invokeMethod("transaction", arguments: item.jwsRepresentation)
            }
          }
        }
        let available = try await Product.products(for: ids)
        var rows: [[String: Any]] = []
        for id in ids {
          guard let product = available.first(where: { $0.id == id }), let sub = product.subscription, matchesPeriod(id, sub) else { continue }
          let eligible = await sub.isEligibleForIntroOffer
          let offer = sub.introductoryOffer
          let trial = eligible && offer?.paymentMode == .freeTrial && offer?.period.unit == .month &&
            offer?.period.value == 1 && offer?.periodCount == 1
          rows.append(["id": id, "price": product.displayPrice, "trial": trial])
        }
        result(rows); return
      }
      if method == "finish", let id = args["id"] {
        for await item in Transaction.unfinished {
          if case .verified(let tx) = item, String(tx.id) == id, tx.productID.hasPrefix("love.graceconnect.tier_") {
            await tx.finish()
          }
        }
        result(nil); return
      }
      guard !busy else { result(fail); return }
      busy = true
      defer { busy = false }
      if method == "restore" { try await AppStore.sync() }
      for await item in Transaction.currentEntitlements {
        guard case .verified(let tx) = item else { result(fail); return }
        if tx.productID.hasPrefix("love.graceconnect.tier_") {
          result(item.jwsRepresentation); return
        }
      }
      if method == "restore" { result(nil); return }
      guard method == "purchase", let id = args["id"], ids.contains(id),
        let token = UUID(uuidString: args["token"] ?? ""),
        let product = try await Product.products(for: [id]).first, product.displayPrice == args["price"],
        let sub = product.subscription, matchesPeriod(id, sub) else { result(fail); return }
      if #available(iOS 16, *) {
        guard case .verified(let app) = try await AppTransaction.shared,
              app.environment == .sandbox || app.environment == .xcode else { result(fail); return }
      } else { result(fail); return }
      for await item in Transaction.unfinished {
        guard case .verified(let tx) = item else { result(fail); return }
        if tx.productID.hasPrefix("love.graceconnect.tier_") { result(item.jwsRepresentation); return }
      }
      if args["trial"] == "true" {
        guard await sub.isEligibleForIntroOffer, sub.introductoryOffer?.paymentMode == .freeTrial,
          sub.introductoryOffer?.period.unit == .month, sub.introductoryOffer?.period.value == 1, sub.introductoryOffer?.periodCount == 1 else { result(fail); return }
      }
      switch try await product.purchase(options: [.appAccountToken(token)]) {
      case .success(let item):
        guard case .verified(let tx) = item, tx.appAccountToken == token, tx.productID == id else { result(fail); return }
        result(item.jwsRepresentation)
      case .userCancelled: result(nil)
      case .pending: result("pending")
      @unknown default: result(fail)
      }
    } catch { result(FlutterError(code: "store", message: "Could not complete the StoreKit request", details: nil)) }
    #else
    result(FlutterMethodNotImplemented)
    #endif
  }
}
