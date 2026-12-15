import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

struct RoomSheetID: Identifiable {
    let id: String

    init(_ id: String) {
        self.id = id
    }
}

struct WatchPartyShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension View {
    func partyPanel(_ color: Color) -> some View {
        self.padding(18)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .background(color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.075), lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 16, y: 7)
    }
}
