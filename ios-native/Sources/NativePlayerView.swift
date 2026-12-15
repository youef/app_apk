import SwiftUI
import AVKit
import Kingfisher
import UIKit

final class AlezzVideoWatermark: UIView {
    private let logoImage = UIImageView(image: UIImage(named: "AlEzzLogo"))

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        logoImage.translatesAutoresizingMaskIntoConstraints = false
        logoImage.contentMode = .scaleAspectFit
        logoImage.backgroundColor = .clear
        addSubview(logoImage)
        NSLayoutConstraint.activate([
            logoImage.leadingAnchor.constraint(equalTo: leadingAnchor),
            logoImage.trailingAnchor.constraint(equalTo: trailingAnchor),
            logoImage.topAnchor.constraint(equalTo: topAnchor),
            logoImage.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        isAccessibilityElement = true
        accessibilityLabel = "شعار العز TV"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private extension Color {
    static var elevatedFallback: Color { Color(red: 0.15, green: 0.15, blue: 0.17) }
}

struct NativePlayerView: View {
    let url: URL
    let title: String
    let contentID: String
    let nextURL: URL?
    let nextTitle: String?
    var queue: [EpisodeQueueItem] = []
    var introGroupID: String? = nil
    var watchRoomID: String? = nil
    var watchRoomHost: Bool = false
    var watchRoomSession: SessionStore? = nil
    @State private var lastRoomVersion: Int64 = -1
    @State private var lastHistoryWrite = Date.distantPast
    @State private var lastLocalProgressWrite = Date.distantPast
    @State private var lastPlaybackReportAt = Date.distantPast
    var watchHistorySession: SessionStore? = nil
    var watchHistoryItemType: String = "movie"
    var watchHistoryItemID: String? = nil
    var watchHistoryProfileID: String? = nil
    var initialPositionSeconds: Double = 0
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var connectivity: NetworkStatusMonitor
    @State private var didApplyInitialSeek = false
    @State private var player: AVPlayer?
    @State private var isBuffering = true
    @State private var isLocked = false
    @State private var controlsVisible = true
    @State private var currentSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    @State private var isPlaying = false
    @State private var playbackRate: Float = 1.0
    @State private var sleepTimerTask: Task<Void, Never>?
    @State private var sleepTimerLabel: String?
    @State private var lastInteraction = Date()
    @State private var currentTitle = ""
    @State private var currentID = ""
    @State private var activeNextURL: URL?
    @State private var activeNextTitle: String?
    @State private var activeNextID: String?
    @State private var activeQueue: [EpisodeQueueItem] = []
    @State private var activeURL: URL?
    @State private var autoNextCancelled = false
    @State private var showQueue = false
    @State private var showIntroSettings = false
    @State private var introStart: Double = 0
    @State private var introEnd: Double = 90
    @State private var retryCount = 0
    @State private var retryTask: Task<Void, Never>?
    @State private var shouldResumeAfterInterruption = false
    @State private var gestureText: String?
    @State private var gestureOriginTime: Double = 0
    @State private var isAdjustingGesture = false
    @State private var gestureOriginVolume: Float = 1
    @State private var gestureOriginBrightness: CGFloat = UIScreen.main.brightness

    var isLiveContent: Bool = false
    private var isLive: Bool {
        isLiveContent || (player?.currentItem?.duration.isIndefinite ?? false)
    }
    private var remainingSeconds: Double { max(0, durationSeconds - currentSeconds) }
    private var canAdvance: Bool { !isLive && activeNextURL != nil && !autoNextCancelled }
    private var introKeyID: String { introGroupID ?? contentID }
    private var introStartKey: String { "alezz_intro_start_\(introKeyID)" }
    private var introEndKey: String { "alezz_intro_end_\(introKeyID)" }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoController(url: url, contentID: contentID, profileID: watchHistoryProfileID, player: $player, isBuffering: $isBuffering).ignoresSafeArea()
            if isBuffering {
                VStack(spacing: 10) {
                    ProgressView().tint(.white).scaleEffect(1.3)
                    Text(retryCount > 0 ? "جارٍ استعادة الاتصال…" : "جاري تحميل البث…")
                        .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                }.padding(18).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .allowsHitTesting(false)
            }
            if let gestureText {
                Text(gestureText).font(.caption.bold()).foregroundStyle(.white)
                    .padding(12).background(.ultraThinMaterial, in: Capsule())
            }
            if isLocked {
                VStack { HStack { Spacer(); Button { isLocked = false; revealControls() } label: {
                    Label("فتح القفل", systemImage: "lock.open.fill").font(.caption.bold()).padding(12)
                        .background(.ultraThinMaterial, in: Capsule()).foregroundStyle(.white)
                }}; Spacer() }.padding()
            } else if controlsVisible { playerControls.transition(.opacity) }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 16)
            .onChanged { value in
                guard !isLocked else { return }
                if !isAdjustingGesture {
                    gestureOriginTime = currentSeconds
                    gestureOriginVolume = player?.volume ?? 1
                    gestureOriginBrightness = UIScreen.main.brightness
                    isAdjustingGesture = true
                }
                if abs(value.translation.width) > abs(value.translation.height) {
                    guard !isLive else { return }
                    let target = max(0, min(durationSeconds, gestureOriginTime + Double(value.translation.width) * 0.45))
                    player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                    currentSeconds = target
                    gestureText = "التقديم / التأخير  \(timeText(target))"
                } else {
                    let delta = Float(-value.translation.height / 260)
                    if value.startLocation.x > UIScreen.main.bounds.width * 0.52 {
                        let volume = max(0, min(1, gestureOriginVolume + delta))
                        player?.volume = volume
                        gestureText = "الصوت \(Int(volume * 100))٪"
                    } else {
                        let brightness = max(0.05, min(1, gestureOriginBrightness - value.translation.height / 500))
                        UIScreen.main.brightness = brightness
                        gestureText = "السطوع \(Int(brightness * 100))٪"
                    }
                }
            }
            .onEnded { _ in
                isAdjustingGesture = false
                gestureOriginTime = currentSeconds
                gestureOriginVolume = player?.volume ?? 1
                gestureOriginBrightness = UIScreen.main.brightness
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { gestureText = nil }
                revealControls()
            })
        .onTapGesture {
            guard !isLocked else { return }
            if controlsVisible { withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = false } }
            else { revealControls() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
            guard let ended = note.object as? AVPlayerItem, ended === player?.currentItem else { return }
            WatchProgress.markCompleted(currentID)
            if canAdvance, let target = activeNextURL { playNext(target, title: activeNextTitle, id: activeNextID) }
            else { isPlaying = false; revealControls() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemPlaybackStalled)) { _ in retryPlayback(reason: "playback_stalled") }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { _ in retryPlayback(reason: "failed_to_play_to_end") }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            handleAudioInterruption(note)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            handleAudioRouteChange(note)
        }
        .onChange(of: connectivity.isConnected) { isConnected in
            guard isConnected,
                  isBuffering || player?.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            retryCount = 0
            retryPlayback(reason: "network_recovered")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveProgress(force: true)
            Task { await syncWatchHistory(force: true) }
        }
        .onDisappear {
            retryTask?.cancel()
            saveProgress(force: true)
            Task { await syncWatchHistory(force: true) }
        }
        .task {
            currentTitle = title
            currentID = contentID
            activeURL = url
            activeNextURL = nextURL
            activeNextTitle = nextTitle
            activeNextID = queue.first?.id
            activeQueue = queue
            introStart = UserDefaults.standard.object(forKey: introStartKey) as? Double ?? 0
            introEnd = UserDefaults.standard.object(forKey: introEndKey) as? Double ?? 90
            while !Task.isCancelled {
                if let player {
                    if !didApplyInitialSeek {
                        let target = max(0, initialPositionSeconds)
                        if target > 0 {
                            await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                            currentSeconds = target
                        }
                        didApplyInitialSeek = true
                    }
                    let t = player.currentTime().seconds
                    if t.isFinite { currentSeconds = max(0, t) }
                    let d = player.currentItem?.duration.seconds ?? 0
                    durationSeconds = d.isFinite && d > 0 ? d : 0
                    isPlaying = player.timeControlStatus == .playing
                    if isPlaying { retryCount = 0 }
                    isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                    if canAdvance && !autoNextCancelled && remainingSeconds <= 10 && remainingSeconds > 0 {
                        // The displayed countdown follows the actual remaining playback time.
                    }
                }
                if isPlaying && controlsVisible && !isLocked && Date().timeIntervalSince(lastInteraction) >= 4 {
                    withAnimation(.easeOut(duration: 0.25)) { controlsVisible = false }
                }
                saveProgress()
                await syncWatchHistory()

                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        .task(id: watchRoomID) {
            guard let roomID = watchRoomID, let roomSession = watchRoomSession else { return }
            while !Task.isCancelled {
                do {
                    let token = try await roomSession.validAccessToken()
                    let room = try await Backend.shared.watchRoom(id: roomID, accessToken: token)
                    if watchRoomHost {
                        try await Backend.shared.updateWatchRoom(roomID: roomID, positionMS: Int64(max(0, currentSeconds) * 1000), playing: isPlaying, rate: 1.0, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
                    } else if room.state_version != lastRoomVersion {
                        lastRoomVersion = room.state_version
                        let target = Double(room.playback_position_ms) / 1000.0
                        if abs(currentSeconds - target) > 2.0 {
                            await player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                            currentSeconds = target
                        }
                        if room.is_playing { player?.play() } else { player?.pause() }
                    }
                } catch { /* Keep local playback alive if room sync is temporarily unavailable. */ }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(isPresented: $showIntroSettings) { introSettings }
        .onDisappear { saveProgress(force: true); sleepTimerTask?.cancel(); retryTask?.cancel() }
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
    }

    private var playerControls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { saveProgress(force: true); dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(currentTitle.isEmpty ? title : currentTitle).font(.subheadline.bold()).lineLimit(1)
                    Text(isLive ? "بث مباشر" : "العز TV").font(.caption2).foregroundStyle(isLive ? .red : .white.opacity(0.65))
                }
                if !isLive && !activeQueue.isEmpty {
                    Button { showQueue = true; revealControls() } label: {
                        Image(systemName: "list.bullet").font(.title3).padding(10).background(.ultraThinMaterial, in: Circle())
                    }.accessibilityLabel("قائمة الحلقات")
                }
                Button { isLocked = true; controlsVisible = false } label: {
                    Image(systemName: "lock.fill").font(.title3).padding(10).background(.ultraThinMaterial, in: Circle())
                }
            }.padding(.horizontal, 18).padding(.top, 18)
            Spacer()
            HStack(spacing: 18) {
                if !isLive { Button { seek(by: -10) } label: { Image(systemName: "gobackward.10").font(.system(size: 27)) } }
                Button { togglePlayback() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: 32, weight: .bold))
                        .frame(width: 62, height: 62).background(Cinema.red, in: Circle())
                }
                if !isLive { Button { seek(by: 10) } label: { Image(systemName: "goforward.10").font(.system(size: 27)) } }
            }
            Spacer()
            VStack(spacing: 10) {
                if !isLive {
                    HStack(spacing: 8) {
                        if currentSeconds >= introStart && currentSeconds <= introEnd {
                            Button { seek(to: introEnd) } label: { Label("تخطي المقدمة", systemImage: "forward.end.fill") }
                            Button { showIntroSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        }
                        if let target = activeNextURL, remainingSeconds <= 30 {
                            Button { playNext(target, title: activeNextTitle, id: activeNextID) } label: { Label("الحلقة التالية", systemImage: "play.fill") }
                        }
                    }.font(.caption.bold()).padding(.horizontal, 13).padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                    VStack(spacing: 5) {
                        Slider(value: Binding(get: { min(max(0, currentSeconds), max(durationSeconds, 1)) },
                                              set: { seek(to: $0) }), in: 0...max(durationSeconds, 1)).tint(Cinema.red)
                        HStack { Text(timeText(currentSeconds)); Spacer(); Text(timeText(durationSeconds)) }
                            .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                    }
                    if canAdvance && isPlaying && remainingSeconds <= 10 && remainingSeconds > 0 {
                        HStack {
                            Button { autoNextCancelled = true } label: { Text("إلغاء الانتقال") }
                            Spacer()
                            Text("الحلقة التالية خلال \(max(1, Int(ceil(remainingSeconds)))) ثوانٍ").font(.caption.bold())
                        }.font(.caption).padding(10).background(.ultraThinMaterial, in: Capsule())
                    }
                } else {
                    Label("مباشر الآن", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.bold()).padding(.horizontal, 13).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                HStack(spacing: 10) {
                    if !isLive {
                        Menu {
                            Button("السرعة 0.5×") { setPlaybackRate(0.5) }
                            Button("السرعة 0.75×") { setPlaybackRate(0.75) }
                            Button("السرعة العادية 1×") { setPlaybackRate(1.0) }
                            Button("السرعة 1.25×") { setPlaybackRate(1.25) }
                            Button("السرعة 1.5×") { setPlaybackRate(1.5) }
                            Button("السرعة 2×") { setPlaybackRate(2.0) }
                        } label: { Label("السرعة \(playbackRate, specifier: "%.2g")×", systemImage: "speedometer") }
                        Menu {
                            Button("إيقاف المؤقت") { cancelSleepTimer() }
                            Button("إيقاف بعد 15 دقيقة") { scheduleSleepTimer(minutes: 15) }
                            Button("إيقاف بعد 30 دقيقة") { scheduleSleepTimer(minutes: 30) }
                            Button("إيقاف بعد 45 دقيقة") { scheduleSleepTimer(minutes: 45) }
                            Button("إيقاف بعد ساعة") { scheduleSleepTimer(minutes: 60) }
                        } label: { Label(sleepTimerLabel ?? "مؤقت النوم", systemImage: "moon.zzz") }
                        Menu {
                            Button("تلقائي (تكيّفي)") { player?.currentItem?.preferredPeakBitRate = 0 }
                            Button("منخفض") { player?.currentItem?.preferredPeakBitRate = 900_000 }
                            Button("متوسط") { player?.currentItem?.preferredPeakBitRate = 2_000_000 }
                            Button("عالٍ") { player?.currentItem?.preferredPeakBitRate = 5_000_000 }
                        } label: { Label("الجودة", systemImage: "4k.tv") }
                    }
                    if !mediaOptions(.legible).isEmpty {
                        Menu {
                            Button("إيقاف الترجمة") { selectMedia(nil, characteristic: .legible) }
                            ForEach(Array(mediaOptions(.legible).enumerated()), id: \.offset) { pair in
                                Button(pair.element.displayName) { selectMedia(pair.element, characteristic: .legible) }
                            }
                        } label: { Label("الترجمة", systemImage: "captions.bubble") }
                    }
                    if !mediaOptions(.audible).isEmpty {
                        Menu {
                            ForEach(Array(mediaOptions(.audible).enumerated()), id: \.offset) { pair in
                                Button(pair.element.displayName) { selectMedia(pair.element, characteristic: .audible) }
                            }
                        } label: { Label("الصوت", systemImage: "waveform") }
                    }
                }.font(.caption.bold()).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
            }.padding(.horizontal, 16).padding(.bottom, 22)
        }
        .foregroundStyle(.white)
        .background { LinearGradient(colors: [.black.opacity(0.62), .clear, .clear, .black.opacity(0.78)],
                                     startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
    }

    private var queueSheet: some View {
        NavigationView {
            List(activeQueue) { episode in
                Button {
                    playNext(episode.url, title: episode.title, id: episode.id)
                    showQueue = false
                } label: {
                    HStack {
                        Image(systemName: "play.circle.fill").foregroundStyle(Cinema.red)
                        Text(episode.title).foregroundStyle(Cinema.primaryText)
                        Spacer()
                    }
                }
            }
            .navigationTitle("الحلقات القادمة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { showQueue = false } } }
        }.environment(\.layoutDirection, .rightToLeft)
    }

    private var introSettings: some View {
        NavigationView {
            Form {
                Section("توقيت المقدمة") {
                    Text("البداية: \(Int(introStart)) ثانية")
                    Slider(value: $introStart, in: 0...600, step: 5)
                    Text("النهاية: \(Int(introEnd)) ثانية")
                    Slider(value: $introEnd, in: max(15, introStart + 15)...900, step: 5)
                    Button("حفظ التوقيت لهذا المسلسل") {
                        UserDefaults.standard.set(introStart, forKey: introStartKey)
                        UserDefaults.standard.set(max(introStart + 15, introEnd), forKey: introEndKey)
                        showIntroSettings = false
                    }
                }
            }
            .navigationTitle("تخصيص المقدمة")
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { showIntroSettings = false } } }
        }.environment(\.layoutDirection, .rightToLeft)
    }

    private func revealControls() {
        lastInteraction = Date()
        withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = true }
    }
    private func togglePlayback() {
        guard let player else { return }
        if player.timeControlStatus == .playing { player.pause() } else { player.playImmediately(atRate: playbackRate) }
        revealControls()
    }
    private func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        if player?.timeControlStatus == .playing { player?.rate = rate }
        revealControls()
    }
    private func scheduleSleepTimer(minutes: Int) {
        sleepTimerTask?.cancel()
        sleepTimerLabel = "الإيقاف بعد \(minutes) د"
        sleepTimerTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                player?.pause()
                saveProgress()
                sleepTimerLabel = nil
                sleepTimerTask = nil
                revealControls()
            }
        }
    }
    private func cancelSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerLabel = nil
        revealControls()
    }
    private func seek(by seconds: Double) { seek(to: currentSeconds + seconds) }
    private func seek(to seconds: Double) {
        guard !isLive, let player else { return }
        let target = max(0, min(seconds, durationSeconds > 0 ? durationSeconds : seconds))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        currentSeconds = target
        revealControls()
    }
    private func playNext(_ nextURL: URL, title nextName: String?, id nextID: String?) {
        guard let player else { return }
        saveProgress(force: true)
        currentSeconds = 0; durationSeconds = 0; isBuffering = true; retryCount = 0; autoNextCancelled = false
        if let nextName { currentTitle = nextName }
        if let nextID { currentID = nextID }
        activeURL = nextURL
        if let nextID, let index = activeQueue.firstIndex(where: { $0.id == nextID }) {
            activeQueue = Array(activeQueue.dropFirst(index + 1))
        } else if let first = activeQueue.first, first.url == nextURL {
            activeQueue.removeFirst()
        }
        activeNextURL = activeQueue.first?.url
        activeNextTitle = activeQueue.first?.title
        activeNextID = activeQueue.first?.id
        let item = AVPlayerItem(url: nextURL)
        item.preferredForwardBufferDuration = 8
        player.replaceCurrentItem(with: item)
        let saved = WatchProgress.seconds(for: currentID, profileID: watchHistoryProfileID)
        if saved > 5 { player.seek(to: CMTime(seconds: saved, preferredTimescale: 600)) }
        player.playImmediately(atRate: playbackRate)
        revealControls()
    }
    private func retryPlayback(reason: String) {
        guard let player, retryCount < 3, let activeURL else { return }
        if reason != "network_recovered" { reportPlaybackIssue(reason) }
        retryCount += 1
        let saved = player.currentTime().seconds
        let position = saved.isFinite ? max(0, saved) : currentSeconds
        isBuffering = true
        retryTask?.cancel()
        retryTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: UInt64(retryCount) * 1_500_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            let replacement = AVPlayerItem(url: activeURL)
            replacement.preferredForwardBufferDuration = 8
            player.replaceCurrentItem(with: replacement)
            if !isLive { await player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
            player.playImmediately(atRate: playbackRate)
        }
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard let rawValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawValue) else { return }
        switch type {
        case .began:
            shouldResumeAfterInterruption = player?.timeControlStatus == .playing
            saveProgress(force: true)
            player?.pause()
        case .ended:
            let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            let shouldResume = shouldResumeAfterInterruption
            shouldResumeAfterInterruption = false
            guard shouldResume, options.contains(.shouldResume) else { return }
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                player?.playImmediately(atRate: playbackRate)
            } catch {
                AppDiagnostics.record(error, operation: .audioSession)
            }
        @unknown default:
            shouldResumeAfterInterruption = false
        }
    }

    private func handleAudioRouteChange(_ notification: Notification) {
        guard let rawValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: rawValue) == .oldDeviceUnavailable else { return }
        player?.pause()
        saveProgress(force: true)
    }
    private func reportPlaybackIssue(_ reason: String) {
        guard Date().timeIntervalSince(lastPlaybackReportAt) > 30,
              let historySession = watchHistorySession,
              let itemID = watchHistoryItemID else { return }
        lastPlaybackReportAt = Date()
        Task {
            do {
                let token = try await historySession.validAccessToken()
                try await Backend.shared.recordPlaybackIssue(userID: historySession.currentUserID,
                    itemType: watchHistoryItemType, itemID: itemID, errorCode: reason,
                    errorMessage: "AVPlayer reported a stall or playback failure.",
                    positionMS: Int64(max(0, currentSeconds) * 1000), accessToken: token)
            } catch { /* Failure telemetry must never interrupt playback. */ }
        }
    }

    private func syncWatchHistory(force: Bool = false) async {
        guard let historySession = watchHistorySession, !isLive,
              let historyItemID = watchHistoryItemID, !historyItemID.isEmpty,
              !currentID.isEmpty, currentSeconds.isFinite, currentSeconds > 0 else { return }
        guard force || (isPlaying && Date().timeIntervalSince(lastHistoryWrite) >= 15) else { return }
        lastHistoryWrite = Date()
        do {
            let token = try await historySession.validAccessToken()
            try await Backend.shared.recordWatchProgress(itemType: watchHistoryItemType,
                itemID: historyItemID,
                episodeID: watchHistoryItemType == "series" ? currentID : nil,
                profileID: watchHistoryProfileID,
                positionMS: Int64(max(0, currentSeconds) * 1000),
                durationMS: Int64(max(0, durationSeconds) * 1000),
                completed: durationSeconds > 0 && currentSeconds >= durationSeconds * 0.95,
                accessToken: token)
        } catch { /* History sync must never interrupt playback. */ }
    }

    private func saveProgress(force: Bool = false) {
        guard !isLive, currentSeconds.isFinite, currentSeconds > 0, !currentID.isEmpty else { return }
        guard force || Date().timeIntervalSince(lastLocalProgressWrite) >= 5 else { return }
        WatchProgress.save(currentSeconds, for: currentID, profileID: watchHistoryProfileID)
        lastLocalProgressWrite = Date()
    }
    private func mediaOptions(_ characteristic: AVMediaCharacteristic) -> [AVMediaSelectionOption] {
        guard let item = player?.currentItem,
              let group = try? item.asset.mediaSelectionGroup(forMediaCharacteristic: characteristic) else { return [] }
        return group.options
    }
    private func selectMedia(_ option: AVMediaSelectionOption?, characteristic: AVMediaCharacteristic) {
        guard let item = player?.currentItem,
              let group = try? item.asset.mediaSelectionGroup(forMediaCharacteristic: characteristic) else { return }
        item.select(option, in: group); revealControls()
    }
    private func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60) }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
struct VideoController: UIViewControllerRepresentable {
    let url: URL
    let contentID: String
    var profileID: String? = nil
    @Binding var player: AVPlayer?
    @Binding var isBuffering: Bool

    final class Coordinator {
        weak var player: AVPlayer?
        var observer: Any?
        init() {}
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
            try audioSession.setActive(true)
        } catch {
            AppDiagnostics.record(error, operation: .audioSession)
        }

        let controller = AVPlayerViewController()
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 8
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        avPlayer.actionAtItemEnd = .pause
        avPlayer.allowsExternalPlayback = true
        controller.loadViewIfNeeded()
        controller.player = avPlayer
        controller.allowsPictureInPicturePlayback = true
        controller.showsPlaybackControls = false
        context.coordinator.player = avPlayer
        DispatchQueue.main.async { player = avPlayer }

        let watermark = AlezzVideoWatermark()
        watermark.translatesAutoresizingMaskIntoConstraints = false
        watermark.isUserInteractionEnabled = false
        watermark.alpha = 0.92
        controller.contentOverlayView?.addSubview(watermark)
        if let overlay = controller.contentOverlayView {
            NSLayoutConstraint.activate([
                watermark.leftAnchor.constraint(equalTo: overlay.leftAnchor, constant: 18),
                watermark.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 18),
                watermark.widthAnchor.constraint(equalToConstant: 46),
                watermark.heightAnchor.constraint(equalToConstant: 46)
            ])
        }

        let saved = WatchProgress.seconds(for: contentID, profileID: profileID)
        if saved > 5 && !["m3u8", "mpd"].contains(url.pathExtension.lowercased()) {
            avPlayer.seek(to: CMTime(seconds: saved, preferredTimescale: 600))
        }
        context.coordinator.observer = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main
        ) { time in
            isBuffering = avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
            // Progress is persisted by NativePlayerView so it follows episode changes.
        }
        avPlayer.playImmediately(atRate: 1)
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        controller.player?.pause()
        if let observer = coordinator.observer, let player = coordinator.player { player.removeTimeObserver(observer) }
        coordinator.observer = nil
        controller.player = nil
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            AppDiagnostics.record(error, operation: .audioSession)
        }
    }
}
