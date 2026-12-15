import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

extension View {
    func partyPanel(_ color: Color) -> some View {
        self.padding(18)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .background(color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.075), lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 16, y: 7)
    }
}
