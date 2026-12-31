import SwiftUI
import UIKit
import VisionKit
import Vision

/// The camera, reading QR codes until the screen around it is done. Falls back
/// to a text field where there is no camera: KENNI codes are just text.
struct ScannerView: View {
    let onCode: (String) -> Void

    @State private var typedCode = ""
    @State private var isTyping = false

    private var hasCamera: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        VStack(spacing: 14) {
            if hasCamera && !isTyping {
                CameraScanner(onCode: onCode)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .aspectRatio(1, contentMode: .fit)
                    .accessibilityLabel(Text(L("Camera")))
                Button(L("Paste a link or code instead")) { isTyping = true }
                    .buttonStyle(.kenniText)
            } else {
                typing
                if hasCamera {
                    Button(L("Use the camera instead")) { isTyping = false }
                        .buttonStyle(.kenniText)
                }
            }
        }
    }

    private var typing: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField(L("KENNI link or code"), text: $typedCode, axis: .vertical)
                .font(.kenniMono(16, bold: false))
                .lineLimit(3...6)
                .padding(16)
                .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button(L("Use this")) {
                onCode(typedCode.trimmingCharacters(in: .whitespacesAndNewlines))
                typedCode = ""
            }
            .buttonStyle(.kenniPrimary)
            .disabled(typedCode.isEmpty)
        }
    }
}

private struct CameraScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true)
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController,
                                          coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    /// Reports every code that comes into view. Whether it helps is up to the
    /// screen, so a wrong code never ends the scan.
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController,
                         didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in added {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    onCode(value)
                }
            }
        }
    }
}
