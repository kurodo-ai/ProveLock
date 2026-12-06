import SwiftUI
import UIKit
import AVFoundation

/// The in-app camera (`UIImagePickerController`, `sourceType = .camera`).
/// There is deliberately no way to pick from the photo library: only a photo
/// taken on the spot counts as proof. The image is handed back in memory and
/// never written to disk or to the camera roll.
struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    let onCancel: () -> Void

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    /// The user (or a restriction) has turned the camera off for this app.
    static var isAccessDenied: Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: return true
        default: return false
        }
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = false
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture, onCancel: onCancel)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onCapture: (UIImage) -> Void
        private let onCancel: () -> Void

        init(onCapture: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onCapture = onCapture
            self.onCancel = onCancel
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onCapture(image)
            } else {
                onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}

#if targetEnvironment(simulator)
/// Simulator only (the simulator's camera cannot take a real picture):
/// generated stand-ins for a shot, to try both a "matches" and a "does not
/// match" answer from the AI. Not compiled into device builds.
enum SimulatorTestPhoto: CaseIterable, Identifiable {
    case notebook
    case wall

    var id: Self { self }

    var label: String {
        switch self {
        case .notebook: return "テスト写真（勉強中のノート）"
        case .wall: return "テスト写真（白い壁）"
        }
    }

    func makeImage() -> UIImage {
        let size = CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            switch self {
            case .notebook: drawNotebook(in: context.cgContext, size: size)
            case .wall: drawWall(in: context.cgContext, size: size)
            }
        }
    }

    private func drawWall(in cg: CGContext, size: CGSize) {
        UIColor(white: 0.93, alpha: 1).setFill()
        cg.fill(CGRect(origin: .zero, size: size))
        UIColor(white: 0.88, alpha: 1).setFill()
        cg.fill(CGRect(x: 0, y: size.height * 0.82, width: size.width, height: size.height * 0.18))
    }

    private func drawNotebook(in cg: CGContext, size: CGSize) {
        // Desk
        UIColor(red: 0.55, green: 0.39, blue: 0.25, alpha: 1).setFill()
        cg.fill(CGRect(origin: .zero, size: size))

        // Open notebook page, slightly rotated
        cg.saveGState()
        cg.translateBy(x: size.width / 2, y: size.height / 2)
        cg.rotate(by: -0.05)
        let page = CGRect(x: -430, y: -330, width: 860, height: 660)
        UIColor.white.setFill()
        cg.fill(page)

        UIColor(red: 0.62, green: 0.75, blue: 0.92, alpha: 1).setStroke()
        cg.setLineWidth(2)
        for y in stride(from: page.minY + 90, to: page.maxY - 20, by: 52) {
            cg.move(to: CGPoint(x: page.minX + 30, y: y))
            cg.addLine(to: CGPoint(x: page.maxX - 30, y: y))
        }
        cg.strokePath()

        let lines = [
            "11/23  英単語の復習",
            "study  — 勉強する",
            "practice  — 練習する",
            "focus  — 集中する",
            "x² + 3x − 4 = 0  →  x = 1, −4",
        ]
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 40, weight: .medium),
            .foregroundColor: UIColor(red: 0.12, green: 0.15, blue: 0.35, alpha: 1),
        ]
        for (index, line) in lines.enumerated() {
            let y = page.minY + 40 + CGFloat(index) * 104
            (line as NSString).draw(at: CGPoint(x: page.minX + 50, y: y), withAttributes: attributes)
        }
        cg.restoreGState()

        // Pencil
        cg.saveGState()
        cg.translateBy(x: size.width - 260, y: size.height - 120)
        cg.rotate(by: -0.6)
        UIColor(red: 0.98, green: 0.80, blue: 0.20, alpha: 1).setFill()
        cg.fill(CGRect(x: 0, y: 0, width: 300, height: 26))
        UIColor(red: 0.30, green: 0.25, blue: 0.20, alpha: 1).setFill()
        cg.move(to: CGPoint(x: 300, y: 0))
        cg.addLine(to: CGPoint(x: 340, y: 13))
        cg.addLine(to: CGPoint(x: 300, y: 26))
        cg.fillPath()
        cg.restoreGState()
    }
}
#endif
