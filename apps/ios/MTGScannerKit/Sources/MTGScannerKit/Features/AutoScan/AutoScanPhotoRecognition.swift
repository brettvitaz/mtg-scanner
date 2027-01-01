import UIKit

/// Crops captured and imported photos and sends each card to recognition, on the device or on the server.
extension AutoScanViewModel {
    /// Crops the photo off-main and sends each card to recognition.
    ///
    /// The server finds the cards in a whole photo itself, so an uncropped photo goes there as it is.
    /// On-device recognition reads one card at a time, so it always gets crops.
    /// - Parameter cameraPhoto: The camera's own file, if `payload` was trimmed. Only that one says how it was taken.
    @MainActor
    func enqueueCapturedImage(
        _ payload: RecognitionImagePayload, cropEnabled: Bool, cameraPhoto: Data? = nil
    ) async {
        let offline = usesOfflineRecognition
        let photoTakenAt = Date()
        lastCroppedImage = payload.displayImage
        let crops = offline || cropEnabled ? await cropsOfEveryCard(in: payload, cameraPhoto: cameraPhoto) : []
        guard !crops.isEmpty else {
            enqueueAfterCapture(
                payload: payload, cropped: nil, offlineStation: offline, automatic: false, sessionID: nil)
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

    private func cropsOfEveryCard(in payload: RecognitionImagePayload, cameraPhoto: Data?) async -> [UIImage] {
        let image = payload.displayImage
        let crop = cropImage
        let start = ContinuousClock.now
        let crops = await Task.detached(priority: .userInitiated) { await crop(image, nil).crops }.value
#if DEBUG
        if usesOfflineRecognition {
            let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
            let seconds = (ContinuousClock.now - start) / .seconds(1)
            await Task.detached {
                let camera = PhotoCameraSettings(photo: cameraPhoto ?? payload.uploadData)
                OfflineRunLog.standard.recordPhoto(cards: crops.count, size: size, seconds: seconds, camera: camera)
            }.value
        }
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

    var usesOfflineRecognition: Bool {
#if DEBUG
        appModel?.debugOfflineStationRecognition ?? false
#else
        false
#endif
    }

    func enqueueAfterCapture(
        payload: RecognitionImagePayload, cropped: UIImage?, offlineStation: Bool, automatic: Bool, sessionID: UUID?
    ) {
        let crop = cropped.flatMap(RecognitionImagePayload.generatedJPEG(from:))
        recognitionQueue.enqueue(
            payload: crop ?? payload, isCropped: crop != nil, apiBaseURL: apiBaseURL,
            modelContext: modelContext, offlineStation: offlineStation, automatic: automatic,
            sessionID: sessionID
        )
    }
}
