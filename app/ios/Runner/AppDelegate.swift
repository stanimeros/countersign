import Flutter
import LocalAuthentication
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CountersignEnclave") {
      Enclave.register(with: registrar.messenger())
    }
  }
}

/// The device's signing key: ECDSA P-256 in the Secure Enclave, usable only after Face ID
/// (or Touch ID) with the biometrics enrolled when it was made. The private key never
/// leaves the enclave; Dart only ever sees the public key and DER signatures.
///
/// Channel `countersign/enclave`:
///   create()                      -> public key, 65-byte uncompressed point (replaces any old key)
///   publicKey()                   -> public key, or nil when there is none
///   sign({data, reason})          -> DER signature over SHA-256(data); prompts for Face ID
///   delete()                      -> nil
enum Enclave {
  static let tag = "com.stanimeros.countersign.signing".data(using: .utf8)!

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "countersign/enclave", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      // Key operations can block on Face ID: keep them off the main thread.
      DispatchQueue.global(qos: .userInitiated).async {
        let reply: Any?
        do {
          switch call.method {
          case "create":
            reply = FlutterStandardTypedData(bytes: try create())
          case "publicKey":
            reply = try findKey(context: nil).flatMap { try? publicBytes($0) }.map { FlutterStandardTypedData(bytes: $0) }
          case "sign":
            let args = call.arguments as? [String: Any]
            guard let data = (args?["data"] as? FlutterStandardTypedData)?.data, let reason = args?["reason"] as? String else {
              throw EnclaveError("bad_args", "sign needs data and reason")
            }
            reply = FlutterStandardTypedData(bytes: try sign(data, reason: reason))
          case "delete":
            delete()
            reply = nil
          default:
            DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
            return
          }
        } catch let e as EnclaveError {
          reply = FlutterError(code: e.code, message: e.message, details: nil)
        } catch {
          reply = FlutterError(code: "failed", message: error.localizedDescription, details: nil)
        }
        DispatchQueue.main.async { result(reply) }
      }
    }
  }

  struct EnclaveError: Error {
    let code: String
    let message: String
    init(_ code: String, _ message: String) { self.code = code; self.message = message }
  }

  static func create() throws -> Data {
    delete()
    var cfError: Unmanaged<CFError>?
    #if targetEnvironment(simulator)
      // The simulator has no Secure Enclave: a Keychain key behind the same biometric gate.
      let flags: SecAccessControlCreateFlags = [.biometryCurrentSet]
    #else
      let flags: SecAccessControlCreateFlags = [.privateKeyUsage, .biometryCurrentSet]
    #endif
    guard let access = SecAccessControlCreateWithFlags(kCFAllocatorDefault, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, flags, &cfError) else {
      throw mapped(cfError, fallback: "Couldn't set up the key's access control")
    }
    var attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeySizeInBits as String: 256,
      kSecPrivateKeyAttrs as String: [
        kSecAttrIsPermanent as String: true,
        kSecAttrApplicationTag as String: tag,
        kSecAttrAccessControl as String: access,
      ],
    ]
    #if !targetEnvironment(simulator)
      attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
    #endif
    guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &cfError) else {
      throw mapped(cfError, fallback: "Couldn't create the signing key. Is Face ID set up?")
    }
    return try publicBytes(key)
  }

  static func sign(_ data: Data, reason: String) throws -> Data {
    let context = LAContext()
    context.localizedReason = reason
    guard let key = try findKey(context: context) else {
      throw EnclaveError("no_key", "This device has no signing key. Reset it in Settings.")
    }
    var cfError: Unmanaged<CFError>?
    guard let signature = SecKeyCreateSignature(key, .ecdsaSignatureMessageX962SHA256, data as CFData, &cfError) else {
      throw mapped(cfError, fallback: "Signing failed")
    }
    return signature as Data
  }

  static func delete() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: tag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
    ]
    SecItemDelete(query as CFDictionary)
  }

  private static func findKey(context: LAContext?) throws -> SecKey? {
    var query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: tag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecReturnRef as String: true,
    ]
    if let context { query[kSecUseAuthenticationContext as String] = context }
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let item else { throw EnclaveError("failed", "Keychain error \(status)") }
    return (item as! SecKey)
  }

  private static func publicBytes(_ key: SecKey) throws -> Data {
    var cfError: Unmanaged<CFError>?
    guard let pub = SecKeyCopyPublicKey(key), let raw = SecKeyCopyExternalRepresentation(pub, &cfError) as Data?, raw.count == 65 else {
      throw mapped(cfError, fallback: "Couldn't read the public key")
    }
    return raw
  }

  /// Face ID cancelled → "cancelled"; a key invalidated by a Face ID change → "invalidated".
  private static func mapped(_ cfError: Unmanaged<CFError>?, fallback: String) -> EnclaveError {
    guard let error = cfError?.takeRetainedValue() as Error? else { return EnclaveError("failed", fallback) }
    let ns = error as NSError
    if ns.domain == LAErrorDomain {
      switch LAError.Code(rawValue: ns.code) {
      case .userCancel, .appCancel, .systemCancel, .userFallback:
        return EnclaveError("cancelled", "Cancelled")
      case .biometryNotEnrolled, .passcodeNotSet:
        return EnclaveError("no_biometrics", "Set up Face ID and a passcode first")
      case .biometryLockout:
        return EnclaveError("locked_out", "Face ID is locked. Unlock your phone with the passcode and try again.")
      default:
        break
      }
    }
    if ns.domain == NSOSStatusErrorDomain && ns.code == Int(errSecUserCanceled) {
      return EnclaveError("cancelled", "Cancelled")
    }
    if ns.domain == NSOSStatusErrorDomain && ns.code == Int(errSecAuthFailed) {
      return EnclaveError("invalidated", "Face ID changed since this key was made. Reset this device in Settings.")
    }
    return EnclaveError("failed", "\(fallback): \(ns.localizedDescription)")
  }
}
