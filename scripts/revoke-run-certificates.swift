// Revokes the Apple Development certificates this CI run created.
//
// A fresh runner has no signing identity, so `xcodebuild archive -allowProvisioningUpdates` makes a new Apple
// Development certificate through the App Store Connect API key on every run. Left alone they pile up until the
// account hits Apple's limit and archiving fails ("Your account has reached the maximum number of certificates").
// The archive only needs it to sign before export re-signs for distribution, so the run revokes it afterwards.
//
// Only certificates whose private key is in this machine's keychain are touched, matched by serial number, and only
// development ones: distribution certificates and every other machine's certificates are left alone.
//
// Usage: ASC_KEY_PATH=… ASC_KEY_ID=… ASC_ISSUER_ID=… swift scripts/revoke-run-certificates.swift [--dry-run]
// Revokes only when CI=true (GitHub Actions sets it); anywhere else it's a dry run.

import CryptoKit
import Foundation
import Security

struct Failure: Error, CustomStringConvertible {
    let description: String
}

func env(_ name: String) throws -> String {
    guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
        throw Failure(description: "\(name) is not set")
    }
    return value
}

/// Serial numbers (uppercase hex, no leading zeros) of the Apple Development identities in this machine's keychains.
func localDevelopmentSerials() -> Set<String> {
    let query: [CFString: Any] = [
        kSecClass: kSecClassIdentity, kSecMatchLimit: kSecMatchLimitAll, kSecReturnRef: true,
    ]
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
        let identities = result as? [SecIdentity]
    else { return [] }
    var serials = Set<String>()
    for identity in identities {
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate,
            let summary = SecCertificateCopySubjectSummary(certificate) as String?,
            summary.hasPrefix("Apple Development"),
            let data = SecCertificateCopySerialNumberData(certificate, nil) as Data?
        else { continue }
        serials.insert(normalized(data.map { String(format: "%02X", $0) }.joined()))
    }
    return serials
}

func normalized(_ serial: String) -> String {
    let trimmed = serial.uppercased().drop { $0 == "0" }
    return trimmed.isEmpty ? "0" : String(trimmed)
}

func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

/// An App Store Connect API token (ES256 JWT, 10 minutes).
func token(keyPath: String, keyID: String, issuerID: String) throws -> String {
    let pem = try String(contentsOfFile: keyPath, encoding: .utf8)
    let key = try P256.Signing.PrivateKey(pemRepresentation: pem)
    let now = Int(Date().timeIntervalSince1970)
    let header = try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": keyID, "typ": "JWT"])
    let claims = try JSONSerialization.data(withJSONObject: [
        "iss": issuerID, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1",
    ])
    let input = base64URL(header) + "." + base64URL(claims)
    let signature = try key.signature(for: Data(input.utf8))
    return input + "." + base64URL(signature.rawRepresentation)
}

func request(_ method: String, _ url: URL, token: String) async throws -> (Data, Int) {
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let (data, response) = try await URLSession.shared.data(for: request)
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
}

struct CertificatePage: Decodable {
    struct Certificate: Decodable {
        struct Attributes: Decodable {
            let serialNumber: String?
            let certificateType: String?
            let name: String?
        }
        let id: String
        let attributes: Attributes
    }
    struct Links: Decodable { let next: String? }
    let data: [Certificate]
    let links: Links?
}

func run() async throws {
    // On a developer Mac the keychain holds that person's own development certificate: never revoke outside CI.
    let onCI = ProcessInfo.processInfo.environment["CI"] == "true"
    let dryRun = CommandLine.arguments.contains("--dry-run") || !onCI
    if !onCI { print("Not on CI (CI != true): dry run only.") }
    let local = localDevelopmentSerials()
    guard !local.isEmpty else {
        print("No Apple Development identities in this keychain; nothing to revoke.")
        return
    }
    let jwt = try token(
        keyPath: try env("ASC_KEY_PATH"), keyID: try env("ASC_KEY_ID"), issuerID: try env("ASC_ISSUER_ID"))

    var next: URL? = URL(string: "https://api.appstoreconnect.apple.com/v1/certificates?limit=200")
    var matches: [CertificatePage.Certificate] = []
    while let url = next {
        let (data, status) = try await request("GET", url, token: jwt)
        guard status == 200 else {
            throw Failure(description: "listing certificates: HTTP \(status) \(String(decoding: data, as: UTF8.self))")
        }
        let page = try JSONDecoder().decode(CertificatePage.self, from: data)
        matches += page.data.filter { certificate in
            let type = certificate.attributes.certificateType ?? ""
            return type.contains("DEVELOPMENT")
                && local.contains(normalized(certificate.attributes.serialNumber ?? ""))
        }
        next = page.links?.next.flatMap(URL.init(string:))
    }

    guard !matches.isEmpty else {
        print("None of this keychain's \(local.count) development certificate(s) are on the account.")
        return
    }
    for certificate in matches {
        let label = "\(certificate.attributes.name ?? "?") (\(certificate.attributes.serialNumber ?? "?"))"
        if dryRun {
            print("Would revoke \(label)")
            continue
        }
        let url = URL(string: "https://api.appstoreconnect.apple.com/v1/certificates/\(certificate.id)")!
        let (data, status) = try await request("DELETE", url, token: jwt)
        guard status == 204 else {
            throw Failure(description: "revoking \(label): HTTP \(status) \(String(decoding: data, as: UTF8.self))")
        }
        print("Revoked \(label)")
    }
}

do {
    try await run()
} catch {
    // A warning annotation, not a failed job: the upload already happened, and the next run tries again.
    print("::warning::Couldn't revoke this run's development certificate: \(error)")
}
