import SwiftUI
import UniformTypeIdentifiers
import Vision
import ImageIO
import CoreImage

// MARK: - Barcode Image Reader (Vision + CoreImage + OCR Fallback)
enum BarcodeImageReader {
    static func extractBestISBN(from payloads: [String]) -> String? {
        let cleaned = payloads
            .map { OpenLibraryService.normalizeISBN($0) }
            .filter { !$0.isEmpty }

        if let isbn13 = cleaned.first(where: { isValidISBN13($0) }) {
            return isbn13
        }

        if let isbn10 = cleaned.first(where: { isValidISBN10($0) }) {
            return isbn10
        }

        if let prefix13 = cleaned.first(where: {
            $0.count == 13 && ($0.hasPrefix("978") || $0.hasPrefix("979")) && $0.allSatisfy(\.isNumber)
        }) {
            return prefix13
        }

        return cleaned.first
    }

    static func isValidISBN13(_ digits: String) -> Bool {
        guard digits.count == 13,
              digits.hasPrefix("978") || digits.hasPrefix("979"),
              digits.allSatisfy(\.isNumber) else {
            return false
        }
        let values = digits.compactMap { Int(String($0)) }
        guard values.count == 13 else { return false }
        let sum = values.prefix(12).enumerated().reduce(0) { acc, item in
            acc + item.element * (item.offset.isMultiple(of: 2) ? 1 : 3)
        }
        let checkDigit = (10 - (sum % 10)) % 10
        return checkDigit == values[12]
    }

    static func isValidISBN10(_ raw: String) -> Bool {
        let upper = raw.uppercased()
        guard upper.count == 10 else { return false }
        let chars = Array(upper)
        var sum = 0
        for (index, ch) in chars.enumerated() {
            let value: Int
            if index == 9 && ch == "X" {
                value = 10
            } else if let digit = Int(String(ch)) {
                value = digit
            } else {
                return false
            }
            sum += value * (10 - index)
        }
        return sum % 11 == 0
    }

    static func extractISBNFromText(_ lines: [String]) -> String? {
        var candidates: [String] = lines
        if lines.count > 1 {
            for index in 0..<(lines.count - 1) {
                candidates.append("\(lines[index]) \(lines[index + 1])")
            }
        }

        for line in candidates {
            let compact = line
                .uppercased()
                .filter { $0.isNumber || $0 == "X" }
            let chars = Array(compact)
            if chars.count >= 13 {
                for start in 0...(chars.count - 13) {
                    let slice = String(chars[start..<(start + 13)])
                    if isValidISBN13(slice) {
                        return slice
                    }
                }
            }
        }

        for line in candidates {
            let compact = line
                .uppercased()
                .filter { $0.isNumber || $0 == "X" }
            let chars = Array(compact)
            if chars.count >= 10 {
                for start in 0...(chars.count - 10) {
                    let slice = String(chars[start..<(start + 10)])
                    if isValidISBN10(slice) {
                        return slice
                    }
                }
            }
        }

        return nil
    }

    private static func makeHighContrastImage(from cgImage: CGImage?, ciImage: CIImage?) -> CGImage? {
        let inputCI: CIImage
        if let cgImage {
            inputCI = CIImage(cgImage: cgImage)
        } else if let ciImage {
            inputCI = ciImage
        } else {
            return nil
        }

        let colorControls = CIFilter(name: "CIColorControls")
        colorControls?.setValue(inputCI, forKey: kCIInputImageKey)
        colorControls?.setValue(0.0, forKey: kCIInputSaturationKey)
        colorControls?.setValue(2.2, forKey: kCIInputContrastKey)
        colorControls?.setValue(0.05, forKey: kCIInputBrightnessKey)

        let contrasted = colorControls?.outputImage ?? inputCI

        let blur = CIFilter(name: "CIGaussianBlur")
        blur?.setValue(contrasted, forKey: kCIInputImageKey)
        blur?.setValue(0.8, forKey: kCIInputRadiusKey)

        let output = (blur?.outputImage ?? contrasted).cropped(to: inputCI.extent)
        let context = CIContext()
        return context.createCGImage(output, from: inputCI.extent)
    }

    static func detectISBN(in image: UIImage) async throws -> String? {
        let orientation = cgImageOrientation(for: image.imageOrientation)
        let cgImage = image.cgImage
        let ciImage = cgImage == nil ? CIImage(image: image) : nil

        return try await Task.detached(priority: .userInitiated) {
            func makeHandler(targetCG: CGImage?, targetCI: CIImage?) -> VNImageRequestHandler? {
                if let targetCG {
                    return VNImageRequestHandler(cgImage: targetCG, orientation: orientation, options: [:])
                }
                if let targetCI {
                    return VNImageRequestHandler(ciImage: targetCI, orientation: orientation, options: [:])
                }
                return nil
            }

            func detectBarcodes(targetCG: CGImage?, targetCI: CIImage?, symbologies: [VNBarcodeSymbology]?) -> [String] {
                guard let handler = makeHandler(targetCG: targetCG, targetCI: targetCI) else { return [] }
                let request = VNDetectBarcodesRequest()
                if let symbologies {
                    request.symbologies = symbologies
                }
                #if targetEnvironment(simulator)
                request.usesCPUOnly = true
                #endif
                do {
                    try handler.perform([request])
                    return (request.results ?? []).compactMap(\.payloadStringValue)
                } catch {
                    return []
                }
            }

            func recognizeText(targetCG: CGImage?, targetCI: CIImage?) -> [String] {
                guard let handler = makeHandler(targetCG: targetCG, targetCI: targetCI) else { return [] }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                #if targetEnvironment(simulator)
                request.usesCPUOnly = true
                #endif
                do {
                    try handler.perform([request])
                    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                } catch {
                    return []
                }
            }

            // Stage 1: Barcode detection on original image
            var payloads = detectBarcodes(targetCG: cgImage, targetCI: ciImage, symbologies: [.ean13, .ean8, .upce])
            if payloads.isEmpty {
                payloads = detectBarcodes(targetCG: cgImage, targetCI: ciImage, symbologies: nil)
            }
            if let isbn = extractBestISBN(from: payloads) {
                return isbn
            }

            // Stage 2: High-contrast CoreImage preprocessing for textured paper/low-contrast barcodes
            let processedCG = makeHighContrastImage(from: cgImage, ciImage: ciImage)
            if let processedCG {
                var processedPayloads = detectBarcodes(targetCG: processedCG, targetCI: nil, symbologies: [.ean13, .ean8, .upce])
                if processedPayloads.isEmpty {
                    processedPayloads = detectBarcodes(targetCG: processedCG, targetCI: nil, symbologies: nil)
                }
                if let isbn = extractBestISBN(from: processedPayloads) {
                    return isbn
                }
            }

            // Stage 3: OCR fallback for printed ISBN text (e.g. "ISBN 978-989-582-140-2")
            let originalLines = recognizeText(targetCG: cgImage, targetCI: ciImage)
            if let ocrISBN = extractISBNFromText(originalLines) {
                return ocrISBN
            }

            if let processedCG {
                let processedLines = recognizeText(targetCG: processedCG, targetCI: nil)
                if let ocrISBN = extractISBNFromText(processedLines) {
                    return ocrISBN
                }
            }

            return nil
        }.value
    }

    private static func cgImageOrientation(for orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

// MARK: - UIImagePickerController Wrapper (avoids PHAssetExportRequest failures on iOS 16 Simulator)
private struct PhotoLibraryPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onImagePicked: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: PhotoLibraryPicker

        init(_ parent: PhotoLibraryPicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImagePicked(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Aba: Ler Código de Barras por Imagem
struct BarcodeImageTabView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var selectedImage: UIImage? = nil
    @State private var isShowingPhotoPicker = false
    @State private var isShowingFileImporter = false
    @State private var isProcessing = false
    @State private var statusMessage = "A ler código de barras..."
    @State private var detectedISBN: String? = nil
    @State private var errorMessage: String? = nil
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 64

    private let openLibraryService = OpenLibraryService()

    var body: some View {
        NavigationStack(path: $libraryManager.scannerPath) {
            ScrollView {
                VStack(spacing: 20) {
                    if let selectedImage {
                        Image(uiImage: selectedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .cornerRadius(14)
                            .shadow(radius: 4)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "barcode.viewfinder")
                                .font(.system(size: heroIconSize))
                                .foregroundColor(.bookNestAccent)
                                .accessibilityHidden(true)
                            Text("Insere uma imagem com código de barras")
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Text("Escolhe uma imagem da Galeria, dos Ficheiros ou cola uma imagem copiada (Colar Imagem).")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .background(Color(UIColor.secondarySystemBackground))
                        .cornerRadius(16)
                    }

                    if isProcessing {
                        ProgressView(statusMessage)
                            .padding()
                    }

                    if let detectedISBN {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.bookNestAccent)
                            Text("ISBN detetado: \(detectedISBN)")
                                .font(.subheadline.bold())
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(Color.bookNestAccent.opacity(0.1))
                        .cornerRadius(10)
                    }

                    if let errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundColor(.primary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12))
                        .cornerRadius(10)
                    }

                    VStack(spacing: 12) {
                        Button {
                            isShowingPhotoPicker = true
                        } label: {
                            Label("Escolher da Galeria", systemImage: "photo.on.rectangle")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.bookNestButtonTint)
                        .disabled(isProcessing)

                        Button {
                            isShowingFileImporter = true
                        } label: {
                            Label("Escolher dos Ficheiros", systemImage: "folder")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                        .buttonStyle(.bordered)
                        .tint(.bookNestAccent)
                        .disabled(isProcessing)

                        Button {
                            pasteImageFromClipboard()
                        } label: {
                            Label("Colar Imagem", systemImage: "doc.on.clipboard")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                        .buttonStyle(.bordered)
                        .tint(.bookNestAccent)
                        .disabled(isProcessing)
                    }
                }
                .padding()
            }
            .navigationTitle("Ler Código")
            .sheet(isPresented: $isShowingPhotoPicker) {
                PhotoLibraryPicker { image in
                    Task { await processImage(image) }
                }
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.image],
                allowsMultipleSelection: false
            ) { result in
                handleFileImport(result)
            }
        }
    }

    private func pasteImageFromClipboard() {
        errorMessage = nil
        detectedISBN = nil
        guard let image = UIPasteboard.general.image else {
            errorMessage = "Nenhuma imagem encontrada na área de transferência. Copia uma imagem primeiro."
            return
        }
        Task { await processImage(image) }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let didStartAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if didStartAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                Task { await processImage(image) }
            } else {
                errorMessage = "Não foi possível abrir o ficheiro de imagem."
            }
        case .failure(let error):
            errorMessage = "Erro ao importar ficheiro: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func processImage(_ image: UIImage) async {
        selectedImage = image
        isProcessing = true
        statusMessage = "A ler código de barras na imagem..."
        errorMessage = nil
        detectedISBN = nil

        do {
            guard let isbn = try await BarcodeImageReader.detectISBN(in: image) else {
                Haptics.error()
                errorMessage = "Não foi detetado nenhum código de barras na imagem. Tenta outra imagem mais nítida."
                isProcessing = false
                return
            }

            Haptics.success()
            detectedISBN = isbn
            let resolvedBook = try? await openLibraryService.fetchBookBy(isbn: isbn) { status in
                statusMessage = status
            }

            isProcessing = false
            libraryManager.openSearchForISBN(isbn, resolvedBook: resolvedBook)
        } catch {
            Haptics.error()
            errorMessage = "Erro ao ler código de barras: \(error.localizedDescription)"
            isProcessing = false
        }
    }
}
