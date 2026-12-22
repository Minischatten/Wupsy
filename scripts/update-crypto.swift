// Ed25519 with Apple's CryptoKit, independent of Sparkle's own implementation.
//   swift update-crypto.swift public                      private key on stdin, prints the public key
//   swift update-crypto.swift verify <public key> <signature> <file>
//   swift update-crypto.swift language <file>             prints de or en
// Never prints a private key. Exit status 0 only on success.
import CryptoKit
import Foundation
import NaturalLanguage

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("update-crypto: \(text)\n".utf8))
    exit(1)
}
let arguments = Array(CommandLine.arguments.dropFirst())
switch (arguments.first, arguments.count) {
case ("public", 1):
    let text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let seed = Data(base64Encoded: text), seed.count == 32,
        let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: seed)
    else { fail("no valid private key on standard input") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case ("verify", 4):
    guard let raw = Data(base64Encoded: arguments[1]), raw.count == 32,
        let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
    else { fail("invalid public key") }
    guard let signature = Data(base64Encoded: arguments[2]), signature.count == 64
    else { fail("invalid signature format") }
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[3]))
    else { fail("file not readable") }
    guard key.isValidSignature(signature, for: data) else { fail("signature does not match") }
    print("valid")
case ("language", 2):
    guard let text = try? String(contentsOfFile: arguments[1], encoding: .utf8)
    else { fail("file not readable") }
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = [.german, .english]
    recognizer.processString(text)
    guard let language = recognizer.dominantLanguage else { fail("language not recognized") }
    print(language.rawValue)
default:
    fail("wrong call")
}
