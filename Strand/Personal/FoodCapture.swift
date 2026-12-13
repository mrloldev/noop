import SwiftUI
import Vision
#if canImport(PhotosUI)
import PhotosUI
#endif
#if canImport(UIKit)
import UIKit
import AVFoundation
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

#if canImport(UIKit)
enum FoodPhotoRead {
    static func draft(from image: UIImage) async -> FoodDraft {
        guard let cg = downsampled(image) else {
            return FoodDraft(name: "", macros: .zero, note: "That photo could not be read. Type the meal instead.")
        }
        let text = recognizeText(cg)
        if let label = FoodLog.labelDraft(from: text) { return label }
        let labels = classify(cg)
        if let known = FoodLog.pantryMatch(labels: labels) { return known }
        if let estimated = await estimate(labels: labels) { return estimated }
        return FoodDraft(name: "", macros: .zero,
                          note: "The photo did not match a known meal. Name it and fill the numbers.")
    }

    private static func downsampled(_ image: UIImage) -> CGImage? {
        let maxSide: CGFloat = 1024
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.cgImage
    }

    private static func recognizeText(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static func classify(_ image: CGImage) -> [String] {
        let request = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        return (request.results ?? [])
            .filter { $0.confidence > 0.08 }
            .prefix(8)
            .map(\.identifier)
    }

    private static func estimate(labels: [String]) async -> FoodDraft? {
        let names = labels.prefix(4).joined(separator: ", ")
        guard !names.isEmpty else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { return nil }
            let session = LanguageModelSession(instructions: """
                Estimate one plated serving of food. Use whole numbers in grams and kilocalories. \
                If the words are not food, use zeros and the name Unknown.
                """)
            let prompt = "The camera classified this photo as: \(names). Estimate one serving."
            do {
                let response = try await session.respond(to: prompt, generating: PlateEstimate.self)
                let plate = response.content
                let macros = FoodLog.sanitize(FoodMacros(kcal: plate.kcal, protein: plate.protein,
                                                          carbs: plate.carbs, fat: plate.fat, fiber: plate.fiber))
                guard !macros.isEmpty, plate.name.caseInsensitiveCompare("Unknown") != .orderedSame else { return nil }
                return FoodDraft(name: FoodLog.clippedName(plate.name), macros: macros,
                                  note: "Estimated on this phone from the photo. Change anything that looks wrong.")
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct PlateEstimate {
    var name: String
    var kcal: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var fiber: Int
}
#endif

struct MealCamera: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: MealCamera
        init(_ parent: MealCamera) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.image = info[.originalImage] as? UIImage
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

struct ProductCodeScanner: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var sent = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.ean8, .ean13, .upce, .code128, .qr]
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.frame = view.bounds
            preview.videoGravity = .resizeAspectFill
            view.layer.addSublayer(preview)
            DispatchQueue.global(qos: .userInitiated).async { [session] in session.startRunning() }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            (view.layer.sublayers?.first as? AVCaptureVideoPreviewLayer)?.frame = view.bounds
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if session.isRunning { session.stopRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard !sent, let code = objects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first?.stringValue else { return }
            sent = true
            session.stopRunning()
            onCode?(code)
        }
    }
}
#endif

enum FoodCodeLookup {
    static func draft(for raw: String) async -> FoodDraft? {
        if let cached = cached(raw) { return cached }
        guard let digits = FoodLog.digits(in: raw) else {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count < 80, FoodLog.digits(in: name) == nil else { return nil }
            return FoodDraft(name: name, macros: .zero, note: "That code was not a product number. Name the food and add the numbers.")
        }
        var request = URLRequest(url: URL(string: "https://world.openfoodfacts.org/api/v2/product/\(digits).json?fields=product_name,nutriments")!)
        request.timeoutInterval = 12
        request.setValue("NOOP personal food log", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let draft = FoodLog.draft(fromOpenFoodFacts: data) else { return nil }
        UserDefaults.standard.set(FoodLog.encodeTemplates([
            FoodTemplate(id: "code-\(digits)", name: draft.name, kcal: draft.macros.kcal,
                         protein: draft.macros.protein, carbs: draft.macros.carbs, fat: draft.macros.fat,
                         fiber: draft.macros.fiber, frequent: false, code: digits),
        ]), forKey: "personal.foodCode.\(digits)")
        return draft
    }

    private static func cached(_ raw: String) -> FoodDraft? {
        guard let digits = FoodLog.digits(in: raw),
              let rawJSON = UserDefaults.standard.string(forKey: "personal.foodCode.\(digits)"),
              let template = FoodLog.decodeTemplates(rawJSON).first else { return nil }
        return FoodDraft(name: template.name,
                          macros: FoodMacros(kcal: template.kcal, protein: template.protein, carbs: template.carbs,
                                              fat: template.fat, fiber: template.fiber),
                          note: "From a code you scanned before. It stayed on this phone.")
    }
}
