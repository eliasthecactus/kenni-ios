import CoreImage
import CryptoKit
import Foundation
import SwiftUI
import Testing
@testable import kenni

@MainActor
struct DesignTests {
    private func contact(_ byte: UInt8, _ name: String, color: Int? = nil) -> Contact {
        let contact = Contact(idKey: Data(repeating: byte, count: 32), kaKey: Data(), name: name)
        contact.colorIndex = color
        return contact
    }

    @Test func sealsComeFromTheKeyAlone() {
        let key = Data(repeating: 7, count: 32)
        #expect(SealPattern(key: key) == SealPattern(key: key))
        #expect(SealPattern(key: key).whole() == SealPattern(key: key).whole())
        let seals = (0..<100).map { SealPattern(key: Data(repeating: $0, count: 32)) }
        let twins = seals.indices.filter { i in seals.indices.contains { $0 < i && seals[$0] == seals[i] } }
        #expect(twins.isEmpty)
    }

    /// Somebody pretending to be Nora must not get Nora's colour.
    @Test func namesakesNeverShareAColour() {
        for color in PersonColor.all.indices {
            let nora = contact(1, "Nora", color: color)
            // Everyone else uses the other colours, so Nora's is the least used.
            let others = PersonColor.all.indices.filter { $0 != color }.flatMap { index in
                (0..<3).map { contact(UInt8(10 + index * 3 + $0), "P\(index)\($0)", color: index) }
            }
            let fake = contact(2, " nora ")
            #expect(PersonColor.pick(for: fake, among: [nora] + others) != color)
        }
    }

    @Test func coloursAreSharedOutEvenly() {
        var people: [Contact] = []
        for index in 0..<16 {
            let person = contact(UInt8(index), "Person \(index)")
            person.colorIndex = PersonColor.pick(for: person, among: people)
            people.append(person)
        }
        for color in PersonColor.all.indices {
            #expect(people.filter { $0.colorIndex == color }.count == 2)
        }
    }

    /// The seal covers the middle of the code. It has to stay readable, also for
    /// the largest code we show and a long name.
    @Test(arguments: ["Nora", "Maria-Magdalena von Allmen-Zurbriggen"])
    func codesWithASealStillScan(name: String) throws {
        let identity = try KenniIdentity(entropy: Data(repeating: 9, count: 16))
        let session = try MeetSession(identity: identity, name: name)
        for code in [try session.card(), try session.reply(to: Data(repeating: 1, count: 32), nonce: session.nonce),
                     try session.finish(for: Data(repeating: 1, count: 32), nonce: session.nonce)] {
            let renderer = ImageRenderer(content: QRCodeView(content: code, sealKey: identity.publicKey)
                .frame(width: 330, height: 330).background(PersonColor.own.base))
            renderer.scale = 3
            let image = CIImage(cgImage: try #require(renderer.cgImage))
            let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                                   options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
            let found = detector.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
            #expect(found == [code])
        }
    }

    @Test func codesAreGroupedAndCleaned() {
        #expect(CodeFormat.grouped("482913") == "482 913")
        #expect(CodeFormat.grouped("48") == "48")
        #expect(CodeFormat.digits(" 482-913 7") == "482913")
        #expect(CodeFormat.digits("٤٨٢٩١٣") == "482913")
    }
}

@MainActor
struct RouterTests {
    @Test func questionsGoAheadOfThingsThatCanWait() {
        let router = AppRouter()
        let alert = Incoming.alert(UUID())
        router.open(alert)
        router.open(.request("first"))
        router.open(.request("second"))
        router.open(.request("first"))
        #expect(router.incoming == [.request("first"), .request("second"), alert])
        router.close(.request("first"))
        #expect(router.incoming == [.request("second"), alert])
    }

    @Test func aCompanySetupIsNotInterrupted() {
        let router = AppRouter()
        router.open(.businessEnrollment(token: "t"))
        router.open(.request("q"))
        #expect(router.incoming.first == .businessEnrollment(token: "t"))
    }
}
