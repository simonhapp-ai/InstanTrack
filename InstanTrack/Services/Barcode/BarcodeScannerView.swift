import SwiftUI
#if canImport(VisionKit)
import VisionKit
#endif

/// VisionKit `DataScannerViewController` wrapped for SwiftUI (EAN/UPC barcodes only).
struct BarcodeScannerView: UIViewControllerRepresentable {
    let onBarcode: (String) -> Void

    static var isSupported: Bool {
        #if canImport(VisionKit) && !targetEnvironment(simulator)
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
        #else
        false
        #endif
    }

    func makeUIViewController(context: Context) -> UIViewController {
        #if canImport(VisionKit) && !targetEnvironment(simulator)
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
        #else
        return UIViewController()
        #endif
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: Coordinator) {
        #if canImport(VisionKit) && !targetEnvironment(simulator)
        (controller as? DataScannerViewController)?.stopScanning()
        #endif
    }

    func makeCoordinator() -> Coordinator { Coordinator(onBarcode: onBarcode) }

    final class Coordinator: NSObject {
        let onBarcode: (String) -> Void
        init(onBarcode: @escaping (String) -> Void) { self.onBarcode = onBarcode }
    }
}

#if canImport(VisionKit) && !targetEnvironment(simulator)
extension BarcodeScannerView.Coordinator: DataScannerViewControllerDelegate {
    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        for item in addedItems {
            if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                onBarcode(value)
                return
            }
        }
    }
}
#endif
