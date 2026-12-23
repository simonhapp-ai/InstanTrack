import UIKit
import Vision
import InstanTrackKit

/// Apple's built-in image classifier (Vision): free, offline, on every iPhone – no Apple Intelligence needed.
/// It names what is on the photo; amounts are the usual portions (see `PhotoLabelMapper`).
nonisolated enum VisionFoodClassifier {
    @concurrent
    static func labels(in image: UIImage) async throws -> [PhotoLabel] {
        guard let cgImage = image.cgImage else { throw FoodAIError.nothingFound }
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage: cgImage, orientation: image.imageOrientation.cgOrientation).perform([request])
        return (request.results ?? []).filter { $0.confidence >= 0.05 }.map {
            // Apple's own curve per label: reliable = right in 9 of 10 cases.
            PhotoLabel($0.identifier, confidence: Double($0.confidence), isReliable: $0.hasMinimumRecall(0.01, forPrecision: 0.9))
        }
    }
}
