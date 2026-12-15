import SwiftUI
import AVKit
import Kingfisher
import UIKit

extension CatalogItem {
    var poster: URL? { URL(string: poster_url?.isEmpty == false ? poster_url! : (backdrop_url ?? "")) }
    var isChannel: Bool { playback_mode != nil }
    var ageRatingLabel: String? {
        guard let rating = age_rating?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rating.isEmpty else { return nil }
        return rating.caseInsensitiveCompare("all") == .orderedSame
            ? "مناسب للجميع"
            : "التصنيف \(rating)"
    }
}
