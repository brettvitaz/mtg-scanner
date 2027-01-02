import UIKit

/// Crops captured and imported photos and has the phone recognize each card.
extension AutoScanViewModel {
    /// Crops the photo off-main and sends each card to recognition, which reads one card at a time.
    /// - Parameter cameraPhoto: The camera's own file, if `payload` was trimmed. Only that one says how it was taken.
    @MainActor
    func enqueueCapturedImage(
        _ payload: RecognitionImagePayload, cameraPhoto: Data? = nil
    ) async {
        let photoTakenAt = Date()
        lastCroppedImage = payload.displayImage
        let crops = await cropsOfEveryCard(in: payload, cameraPhoto: cameraPhoto)
        guard !crops.isEmpty else {
            enqueueAfterCapture(payload: payload, cropped: nil, automatic: false, sessionID: nil)
            return
        }
        for crop in crops {
            recognitionQueue.enqueue(
                image: crop, isCropped: true, apiBaseURL: apiBaseURL, modelContext: modelContext,
                offlineStation: true, photoTakenAt: photoTakenAt
            )
        }
    }

    @MainActor
    func enqueueCapturedImage(_ image: UIImage) async {
        guard let payload = RecognitionImagePayload.generatedJPEG(from: image) else { return }
        await enqueueCapturedImage(payload)
    }

    // MARK: - Finding cards

    private func cropsOfEveryCard(in payload: RecognitionImagePayload, cameraPhoto: Data?) async -> [UIImage] {
        let image = payload.displayImage
        let crop = cropImage
#if DEBUG
        let start = ContinuousClock.now
#endif
        let crops = await Task.detached(priority: .userInitiated) { await crop(image, nil).crops }.value
#if DEBUG
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let seconds = (ContinuousClock.now - start) / .seconds(1)
        await Task.detached {
            let camera = PhotoCameraSettings(photo: cameraPhoto ?? payload.uploadData)
            OfflineRunLog.standard.recordPhoto(cards: crops.count, size: size, seconds: seconds, camera: camera)
        }.value
#endif
        return crops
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

    func enqueueAfterCapture(
        payload: RecognitionImagePayload, cropped: UIImage?, automatic: Bool, sessionID: UUID?
    ) {
        let crop = cropped.flatMap(RecognitionImagePayload.generatedJPEG(from:))
        recognitionQueue.enqueue(
            payload: crop ?? payload, isCropped: crop != nil, apiBaseURL: apiBaseURL,
            modelContext: modelContext, offlineStation: true, automatic: automatic,
            sessionID: sessionID
        )
    }
}
