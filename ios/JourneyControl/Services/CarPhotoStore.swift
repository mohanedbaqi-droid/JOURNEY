import SwiftUI
import UIKit
import Vision
import CoreImage

/// 2.4.154: the customer's own photo of each car, with the background removed
/// on the phone (Apple Vision), saved per car.
enum CarPhotoStore {
    static let revisionKey = "journey.carphoto.rev"

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("carphotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func url(_ deviceID: String) -> URL {
        folder.appendingPathComponent(deviceID.replacingOccurrences(of: "/", with: "_") + ".png")
    }

    static func image(_ deviceID: String) -> UIImage? {
        guard !deviceID.isEmpty else { return nil }
        return UIImage(contentsOfFile: url(deviceID).path)
    }

    static func save(_ image: UIImage, for deviceID: String) {
        guard let data = image.pngData() else { return }
        try? data.write(to: url(deviceID), options: .atomic)
        bump()
    }

    static func remove(_ deviceID: String) {
        try? FileManager.default.removeItem(at: url(deviceID))
        bump()
    }

    private static func bump() {
        let d = UserDefaults.standard
        d.set(d.integer(forKey: revisionKey) &+ 1, forKey: revisionKey)
    }

    /// Cuts the car out of the photo. Returns nil when no object is found.
    static func removeBackground(_ input: UIImage) async -> UIImage? {
        let source = input.normalizedForVision()
        guard let cg = source.cgImage else { return nil }
        do {
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try handler.perform([request])
            guard let result = request.results?.first, !result.allInstances.isEmpty else { return nil }
            let buffer = try result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: true)
            let ci = CIImage(cvPixelBuffer: buffer)
            guard let out = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
            return UIImage(cgImage: out)
        } catch {
            return nil
        }
    }
}

private extension UIImage {
    /// Vision reads raw pixels; draw the photo upright and at most 2000 px wide.
    func normalizedForVision() -> UIImage {
        let maxSide: CGFloat = 2000
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// The customer's car photo on the home screen, with plate and temperatures.
struct CustomCarPhotoView: View {
    let state: VehicleState
    let profile: DeviceProfile
    let image: UIImage

    var body: some View {
        VStack(spacing: 8) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 190)
                .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
            if !profile.plate.isEmpty { IraqPlateView(text: profile.plate).frame(width: 170, height: 40) }
            HStack(spacing: 14) {
                if let t = LastTemps.outside(state) { Label("\(t)°", systemImage: "thermometer.sun.fill").foregroundStyle(.yellow) }
                if let c = LastTemps.cabin(state) { Label("\(Int(c.rounded()))°", systemImage: "car.fill").foregroundStyle(.orange) }
            }
            .font(.caption.bold())
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1794.0 / 1165.0, contentMode: .fit)
    }
}
