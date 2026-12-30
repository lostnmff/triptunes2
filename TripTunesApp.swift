import SwiftUI
import MapKit
import MediaPlayer
import CoreLocation

@main
struct TripTunesApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

@MainActor @Observable
final class Trip {
    var destination = ""
    var status = "اكتب رايح فين ودوس يلا بينا"
    var songs: [MPMediaItem] = []
    var busy = false

    private let location = CLLocationManager()
    private let player = MPMusicPlayerController.applicationQueuePlayer

    func start() {
        location.requestWhenInUseAuthorization()
        location.startUpdatingLocation()
    }

    func go() async {
        busy = true
        defer { busy = false }
        songs = []
        status = "بحسب المشوار..."

        let auth = await withCheckedContinuation { done in
            MPMediaLibrary.requestAuthorization { @Sendable result in
                done.resume(returning: result)
            }
        }
        guard auth == .authorized else {
            status = "اسمح للتطبيق يوصل للموسيقى من الإعدادات"
            return
        }

        do {
            // 1. البحث عن المكان القريب منك
            let search = MKLocalSearch.Request()
            search.naturalLanguageQuery = destination
            location.startUpdatingLocation()
            if let here = location.location?.coordinate {
                search.region = MKCoordinateRegion(
                    center: here,
                    latitudinalMeters: 80_000,
                    longitudinalMeters: 80_000)
            }
            guard let place = try await MKLocalSearch(request: search)
                .start().mapItems.first else {
                status = "مالقيتش المكان ده"
                return
            }

            // 2. المسافة ووقت الوصول بالعربية
            let request = MKDirections.Request()
            request.source = .forCurrentLocation()
            request.destination = place
            request.transportType = .automobile
            let route = try await MKDirections(request: request).calculateETA()

            // 3. أغاني عشوائية لحد ما تغطي وقت المشوار
            var picked: [MPMediaItem] = []
            var total: TimeInterval = 0
            for song in (MPMediaQuery.songs().items ?? []).shuffled()
            where song.playbackDuration > 0 {
                if total >= route.expectedTravelTime { break }
                picked.append(song)
                total += song.playbackDuration
            }
            guard !picked.isEmpty else {
                status = "مكتبتك فاضية، ضيف أغاني من أبل ميوزك الأول"
                return
            }

            // 4. التشغيل (ولو الأغاني أقل من المشوار تتكرر)
            player.setQueue(with: MPMediaItemCollection(items: picked))
            player.shuffleMode = .off
            player.repeatMode = total < route.expectedTravelTime
                ? .all : MPMusicRepeatMode.none
            player.play()

            songs = picked
            let km = String(format: "%.1f", route.distance / 1000)
            let minutes = Int((route.expectedTravelTime / 60).rounded(.up))
            status = """
            \(place.name ?? destination)
            المسافة \(km) كم، حوالي \(minutes) دقيقة
            \(picked.count) أغنية مدتها \(Int(total / 60)) دقيقة
            """
        } catch {
            status = "معرفتش أحسب الطريق. اتأكد من النت وإذن الموقع وجرب تاني"
        }
    }
}

struct ContentView: View {
    @State private var trip = Trip()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("رايح فين؟", text: $trip.destination)
                    Button(trip.busy ? "ثانية واحدة..." : "يلا بينا") {
                        Task { await trip.go() }
                    }
                    .disabled(trip.busy || trip.destination.isEmpty)
                }
                Text(trip.status)
                if !trip.songs.isEmpty {
                    Section("أغاني المشوار") {
                        ForEach(trip.songs, id: \.persistentID) { song in
                            VStack(alignment: .leading) {
                                Text(song.title ?? "بدون اسم")
                                Text(song.artist ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("أغاني المشوار")
            .onAppear { trip.start() }
        }
    }
}
