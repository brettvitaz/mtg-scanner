#if DEBUG
  import Foundation
  import ImageIO

  /// How a photo was taken, as the camera wrote it into the file.
  struct PhotoCameraSettings: Encodable, Equatable {
    let lens: String?
    /// Grows with the zoom, and is the same for two lenses that show the same framing.
    let focalLengthIn35mm: Int?
    let iso: Int?
    let exposureSeconds: Double?

    /// Nil for a picture without camera details, such as a screenshot.
    init?(photo: Data) {
      guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
      else { return nil }
      lens = exif[kCGImagePropertyExifLensModel] as? String
      focalLengthIn35mm = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Int
      iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first
      exposureSeconds = exif[kCGImagePropertyExifExposureTime] as? Double
      if lens == nil, focalLengthIn35mm == nil, iso == nil, exposureSeconds == nil { return nil }
    }
  }
#endif
