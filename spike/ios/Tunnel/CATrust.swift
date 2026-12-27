import Foundation
import Security

/// Whether the system trusts the MITM CA, judged as an app would: a leaf the core issues for a
/// test host, checked under the TLS policy with no anchor of our own.
enum CATrust {
    private static let host = "trust-check.flclashhx-probe.test"

    static func check(_ core: CoreSession) async -> [String: Any] {
        do {
            let issued = try await core.call("mitm.issueCertificate", ["host": host])
            guard let pem = (issued as? [String: Any])?["pem"] as? String else {
                throw ProbeError("no certificate in the answer")
            }
            var chain = certificates(in: pem)
            if chain.count == 1, let ca = try? String(contentsOf: AppGroup.caURL, encoding: .utf8) {
                chain += certificates(in: ca)
            }
            guard !chain.isEmpty else { throw ProbeError("the answer holds no certificate") }
            var trust: SecTrust?
            let policy = SecPolicyCreateSSL(true, host as CFString)
            let status = SecTrustCreateWithCertificates(chain as CFArray, policy, &trust)
            guard status == errSecSuccess, let trust else {
                throw ProbeError("SecTrustCreateWithCertificates \(status)")
            }
            var error: CFError?
            let trusted = SecTrustEvaluateWithError(trust, &error)
            let detail = error.map { CFErrorCopyDescription($0) as String } ?? ""
            ProbeLog.write("ca trusted=\(trusted) \(detail)")
            return ["result": ["trusted": trusted, "detail": detail]]
        } catch {
            ProbeLog.write("ca trust check failed: \(error)")
            return ["error": String(describing: error)]
        }
    }

    private static func certificates(in pem: String) -> [SecCertificate] {
        pem.components(separatedBy: "-----BEGIN CERTIFICATE-----").dropFirst().compactMap { block in
            guard let body = block.components(separatedBy: "-----END CERTIFICATE-----").first,
                  let der = Data(base64Encoded: body, options: .ignoreUnknownCharacters)
            else { return nil }
            return SecCertificateCreateWithData(nil, der as CFData)
        }
    }
}
