// SPDX-License-Identifier: AGPL-3.0-only
//
//  StationImageService.swift
//  TransistorCore
//
//  Downloads remote station artwork/favicons and generates scaled JPEG thumbnails
//  (matches FileHelper.saveStationImage and DownloadHelper.updateStationImage).
//

import Foundation
import UIKit

public struct ProcessedStationImage: Equatable {
    public let largeImageData: Data
    public let smallImageData: Data
    public let mainColorARGB: Int
}

public protocol StationImageProcessingProtocol {
    func downloadAndProcessImage(from urlString: String) async -> ProcessedStationImage?
    func processImageData(_ data: Data) -> ProcessedStationImage?
}

public final class StationImageService: StationImageProcessingProtocol, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func downloadAndProcessImage(from urlString: String) async -> ProcessedStationImage? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue(TransistorKeys.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return processImageData(data)
        } catch {
            return nil
        }
    }

    public func processImageData(_ data: Data) -> ProcessedStationImage? {
        guard let image = UIImage(data: data) else { return nil }
        let mainColor = ColorHelper.extractMainColorARGB(from: data)
        let largeData = Self.scaledCenterCroppedJPEG(from: image, targetSize: CGFloat(TransistorKeys.sizeStationImage))
        let smallData = Self.scaledCenterCroppedJPEG(from: image, targetSize: CGFloat(TransistorKeys.sizeStationImageSmall))
        guard let large = largeData ?? data as Data?,
              let small = smallData ?? data as Data? else {
            return nil
        }
        return ProcessedStationImage(
            largeImageData: large,
            smallImageData: small,
            mainColorARGB: mainColor
        )
    }

    public static func scaledCenterCroppedJPEG(from image: UIImage, targetSize: CGFloat) -> Data? {
        let side = max(1, targetSize)
        let outputSize = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: outputSize, format: format)
        let rendered = renderer.image { _ in
            let imgSize = image.size
            guard imgSize.width > 0, imgSize.height > 0 else { return }
            let scale = max(side / imgSize.width, side / imgSize.height)
            let scaledW = imgSize.width * scale
            let scaledH = imgSize.height * scale
            let originX = (side - scaledW) / 2.0
            let originY = (side - scaledH) / 2.0
            image.draw(in: CGRect(x: originX, y: originY, width: scaledW, height: scaledH))
        }
        return rendered.jpegData(compressionQuality: TransistorKeys.imageJpegCompressionQuality)
    }
}
