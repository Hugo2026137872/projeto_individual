import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import Vision
import ImageIO

// MARK: - Barcode Image Reader (Vision)
enum BarcodeImageReader {
    static func extractBestISBN(from payloads: [String]) -> String? {
        let cleaned = payloads
            .map { OpenLibraryService.normalizeISBN($0) }
            .filter { !$0.isEmpty }

        if let isbn13 = cleaned.first(where: {
            $0.count == 13 && ($0.hasPrefix("978") || $0.hasPrefix("979")) && $0.allSatisfy(\.isNumber)
        }) {
            return isbn13
        }

        if let isbn10 = cleaned.first(where: { $0.count == 10 }) {
            return isbn10
        }

        return cleaned.first
    }

    static func detectISBN(in image: UIImage) async throws -> String? {
        let orientation = cgImageOrientation(for: image.imageOrientation)
        let cgImage = image.cgImage
        let ciImage = cgImage == nil ? CIImage(image: image) : nil

        return try await Task.detached(priority: .userInitiated) {
            func performDetection(symbologies: [VNBarcodeSymbology]?) throws -> [String] {
                let request = VNDetectBarcodesRequest()
                if let symbologies {
                    request.symbologies = symbologies
                }

                let handler: VNImageRequestHandler
                if let cgImage {
                    handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
                } else if let ciImage {
                    handler = VNImageRequestHandler(ciImage: ciImage, orientation: orientation, options: [:])
                } else {
                    return []
                }

                try handler.perform([request])
                let observations = request.results ?? []
                return observations.compactMap(\.payloadStringValue)
            }

            var payloads = try performDetection(symbologies: [.ean13, .ean8, .upce])
            if payloads.isEmpty {
                payloads = try performDetection(symbologies: nil)
            }
            return extractBestISBN(from: payloads)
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

// MARK: - Aba: Ler Código de Barras por Imagem
struct BarcodeImageTabView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var selectedImage: UIImage? = nil
    @State private var isShowingFileImporter = false
    @State private var isProcessing = false
    @State private var detectedISBN: String? = nil
    @State private var errorMessage: String? = nil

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
                                .font(.system(size: 64))
                                .foregroundColor(.green)
                            Text("Insere uma imagem com código de barras")
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Text("Carrega uma foto da galeria ou dos ficheiros. No Simulador iOS podes arrastar uma imagem diretamente para a janela do simulador para a guardar na Galeria.")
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
                        ProgressView("A ler código de barras e a procurar livro...")
                            .padding()
                    }

                    if let detectedISBN {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("ISBN detetado: \(detectedISBN)")
                                .font(.subheadline.bold())
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(Color.green.opacity(0.1))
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
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label("Escolher da Galeria", systemImage: "photo.on.rectangle")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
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
                        .tint(.green)
                        .disabled(isProcessing)
                    }
                }
                .padding()
            }
            .navigationTitle("Ler Código")
            .onChange(of: selectedPhotoItem) { newItem in
                guard let newItem else { return }
                Task { await loadPhotoItem(newItem) }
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

    @MainActor
    private func loadPhotoItem(_ item: PhotosPickerItem) async {
        errorMessage = nil
        detectedISBN = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                errorMessage = "Não foi possível carregar a imagem selecionada."
                return
            }
            await processImage(image)
        } catch {
            errorMessage = "Erro ao carregar imagem: \(error.localizedDescription)"
        }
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
        errorMessage = nil
        detectedISBN = nil

        do {
            guard let isbn = try await BarcodeImageReader.detectISBN(in: image) else {
                errorMessage = "Não foi detetado nenhum código de barras na imagem. Tenta outra imagem mais nítida."
                isProcessing = false
                return
            }

            detectedISBN = isbn
            var resolvedBook = try? await openLibraryService.fetchBookBy(isbn: isbn)
            if resolvedBook == nil {
                resolvedBook = try? await openLibraryService.searchBooks(query: isbn).first
            }

            isProcessing = false
            libraryManager.openSearchForISBN(isbn, resolvedBook: resolvedBook)
        } catch {
            errorMessage = "Erro ao ler código de barras: \(error.localizedDescription)"
            isProcessing = false
        }
    }
}
