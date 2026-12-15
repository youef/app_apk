import SwiftUI
import AVKit
import Kingfisher
import UIKit

extension CatalogItem {
    var poster: URL? { URL(string: poster_url?.isEmpty == false ? poster_url! : (backdrop_url ?? "")) }
    var isChannel: Bool { playback_mode != nil }
}
