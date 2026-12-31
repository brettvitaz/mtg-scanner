import UIKit

/// Crops captured and imported photos and sends each card to recognition, on the device or on the server.
extension AutoScanViewModel {
    /// Crops the photo off-main and sends each card to recognition.
    ///
    /// The server finds the cards in a whole photo itself, so an uncropped photo goes there as it is.
    /// On-device recognition reads one card at a time, so it always gets crops.
    @MainActor
    func enqueueCapturedImage(_ payload: RecognitionImagePayload, cropEnabled: Bool) async {
        let offline = usesOfflineRecognition
        let photoTakenAt = Date()
        lastCroppedImage = payload.displayImage
        let crops = if offline {
            await cropsOfEveryCard(in: payload.displayImage)
        } else if cropEnabled {
            await separateCrops(in: payload.displayImage)
        } else {
            [UIImage]()
        }
        guard !crops.isEmpty else {
            enqueueAfterCapture(payload: payload, cropped: nil, offlineStation: offline, automatic: false)
            return
        }
        for crop in crops {
            guard let cropPayload = RecognitionImagePayload.generatedJPEG(from: crop) else { continue }
            recognitionQueue.enqueue(
                payload: cropPayload, isCropped: true, apiBaseURL: apiBaseURL, modelContext: modelContext,
                offlineStation: offline, photoTakenAt: photoTakenAt
            )
        }
    }

    @MainActor
    func enqueueCapturedImage(_ image: UIImage, cropEnabled: Bool) async {
        guard let payload = RecognitionImagePayload.generatedJPEG(from: image) else { return }
        await enqueueCapturedImage(payload, cropEnabled: cropEnabled)
    }

    // MARK: - Finding cards

    private func separateCrops(in image: UIImage) async -> [UIImage] {
        let crop = cropImage
        return await Task.detached(priority: .userInitiated) { await crop(image, nil).crops }.value
    }

    /// The card model finds cards that the rectangle search misses, so each of its boxes is cropped by
    /// itself. The rectangle search is used when it separates more cards.
    private func cropsOfEveryCard(in image: UIImage) async -> [UIImage] {
        let upright = AutoScanCropHelper.normalizedImage(image)
        guard let cgImage = upright.cgImage else { return [] }
        let boxes = if let detectBoxes { await detectBoxes(cgImage) } else {
            await presenceTracker.detectBoxes(in: cgImage)
        }
        let separate = await separateCrops(in: upright)
        guard boxes.count >= separate.count else { return separate }
        let crop = cropImage
        return await Task.detached(priority: .userInitiated) {
            var crops = [UIImage]()
            for box in boxes {
                let hint = CardCropHint(yoloBoxTopLeft: box, preferSingleCrop: true)
                if let found = await crop(upright, hint).crops.first { crops.append(found) }
            }
            return crops
        }.value
    }

    /// Cuts out the best card in a Station photo.
    func cropCapturedPayload(_ payload: RecognitionImagePayload, requiresCard: Bool) async -> CropResult {
        let uprightImage = AutoScanCropHelper.normalizedImage(payload.displayImage)
        guard let cgImage = uprightImage.cgImage else {
            return CropResult(image: nil, boundingBox: nil)
        }
        let box = if let detectBox {
            await detectBox(cgImage)
        } else {
            await presenceTracker.detectBestBox(in: cgImage, requiresCardSize: requiresCard)
        }
        guard let box else {
            return CropResult(image: nil, boundingBox: nil)
        }
        let hint = CardCropHint(yoloBoxTopLeft: box, preferSingleCrop: true)
        let cropResult = await cropImage(uprightImage, hint)
        let cropped = cropResult.crops.first
        return CropResult(image: cropped, boundingBox: box)
    }

    var usesOfflineRecognition: Bool {
#if DEBUG
        appModel?.debugOfflineStationRecognition ?? false
#else
        false
#endif
    }

    func enqueueAfterCapture(
        payload: RecognitionImagePayload, cropped: UIImage?, offlineStation: Bool, automatic: Bool
    ) {
        let crop = cropped.flatMap(RecognitionImagePayload.generatedJPEG(from:))
        recognitionQueue.enqueue(
            payload: crop ?? payload, isCropped: crop != nil, apiBaseURL: apiBaseURL,
            modelContext: modelContext, offlineStation: offlineStation, automatic: automatic
        )
    }
}
