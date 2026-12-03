import SwiftUI
import VisionKit

struct BarcodeScannerView: View {
    @Binding var scannedISBN: String?
    @Environment(\.dismiss) var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 60

    var body: some View {
        #if targetEnvironment(simulator)
        VStack(spacing: 20) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: heroIconSize))
                .foregroundColor(.secondary)
                .accessibilityHidden(true)

            Text("Câmara indisponível no Simulador iOS")
                .font(.headline)

            Text("Para testar o leitor de códigos de barras real, executa a app num iPhone físico.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Button("Simular Leitura (ISBN: Clean Code)") {
                Haptics.success()
                scannedISBN = "9780132350884"
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(.bookNestButtonTint)

            Button("Cancelar", role: .cancel) {
                dismiss()
            }
        }
        .padding()
        #else
        if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
            ZStack {
                DataScannerRepresentable(scannedISBN: $scannedISBN)
                    .ignoresSafeArea()

                VStack {
                    HStack {
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundColor(.white)
                                .padding()
                        }
                        .accessibilityLabel("Fechar leitor")
                    }

                    Spacer()

                    Text("Aponta para o código de barras e toca para ler")
                        .font(.footnote.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 24)
                }
            }
        } else {
            VStack(spacing: 16) {
                Text("Scanner não suportado neste dispositivo.")
                    .font(.headline)
                Button("Fechar") { dismiss() }
            }
        }
        #endif
    }
}

#if !targetEnvironment(simulator)
struct DataScannerRepresentable: UIViewControllerRepresentable {
    @Binding var scannedISBN: String?
    @Environment(\.dismiss) var dismiss
    
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }
    
    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {
        if !uiViewController.isScanning {
            try? uiViewController.startScanning()
        }
    }

    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let parent: DataScannerRepresentable
        private var didCapture = false

        init(_ parent: DataScannerRepresentable) {
            self.parent = parent
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            guard !didCapture else { return }
            if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                didCapture = true
                dataScanner.stopScanning()
                Haptics.success()
                parent.scannedISBN = value
                parent.dismiss()
            }
        }
    }
}
#endif
