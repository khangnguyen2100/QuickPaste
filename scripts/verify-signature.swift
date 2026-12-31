// Usage: xcrun swift scripts/verify-signature.swift <file> <base64 signature> <base64 public key>
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4,
      let file = FileManager.default.contents(atPath: arguments[1]),
      let signature = Data(base64Encoded: arguments[2]),
      let keyData = Data(base64Encoded: arguments[3]),
      let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
else {
    print("ERROR: Could not read the file, the signature or the public key")
    exit(1)
}
guard publicKey.isValidSignature(signature, for: file) else {
    print("ERROR: The signature doesn't match SUPublicEDKey in Info.plist. It was made with a different private key.")
    exit(1)
}
print("    ✓ EdDSA signature matches SUPublicEDKey")
