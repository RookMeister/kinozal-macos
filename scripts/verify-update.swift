// Checks an update's EdDSA signature against the app's public key (Info.plist SUPublicEDKey), as Sparkle will on
// every install: a feed signed with another key would strand them all.
// Usage: swift scripts/verify-update.swift <public key, base64> <signature, base64> <update archive>
import CryptoKit
import Foundation

let args = CommandLine.arguments
guard args.count == 4,
      let keyData = Data(base64Encoded: args[1]),
      let signature = Data(base64Encoded: args[2]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
      let archive = FileManager.default.contents(atPath: args[3])
else {
    FileHandle.standardError.write(Data("usage: verify-update.swift <public key> <signature> <archive>\n".utf8))
    exit(2)
}
exit(key.isValidSignature(signature, for: archive) ? 0 : 1)
