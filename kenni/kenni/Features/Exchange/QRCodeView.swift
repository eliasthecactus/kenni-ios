import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

enum QRCode {
    private static let context = CIContext()

    /// Correction level M restores up to 15 % of the code. The seal in the middle
    /// hides about 6 %.
    static func image(for string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let ink = output.applyingFilter("CIFalseColor", parameters: [
            "inputColor0": CIColor(red: 0x17 / 255, green: 0x16 / 255, blue: 0x1A / 255),
            "inputColor1": CIColor.white,
        ])
        let scaled = ink.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// A white tile with a QR code and the seal of whoever it belongs to.
struct QRCodeView: View {
    let content: String
    let sealKey: Data
    var sealColor: Color = PersonColor.own.base

    /// Share of the code's width covered by the seal.
    static let sealShare: CGFloat = 0.25

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let code = side * 0.9
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.white)
                if let image = QRCode.image(for: content) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: code, height: code)
                    SealView(key: sealKey, size: code * Self.sealShare * 0.88, color: sealColor, line: 1.1)
                        .frame(width: code * Self.sealShare, height: code * Self.sealShare)
                        .background(.white, in: Circle())
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L("QR code")))
        .accessibilityAddTraits(.isImage)
    }
}
