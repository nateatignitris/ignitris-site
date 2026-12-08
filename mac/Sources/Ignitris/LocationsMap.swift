import SwiftUI
import MapKit
import IgnitrisCore

// The gym's locations on Apple's own map, inside Ignitris: a plain dark map, satellite pictures, or the city in 3D.
// Each location carries its name and the number on show; pick one in the list and the map flies to it.

/// Where the sample gym's locations stand. The sample is a made-up gym, so its locations are placed around one
/// city, each in the part of town its name suggests.
enum SiteCoordinates {
    static let center = CLLocationCoordinate2D(latitude: 45.5152, longitude: -122.6784)

    private static let known: [String: (Double, Double)] = [
        "Downtown": (0.0, 0.0), "Northpark": (0.062, -0.012), "Southport": (-0.071, 0.018),
        "Eastgate": (0.004, 0.118), "Westfield": (0.01, -0.126), "Harbor Point": (0.048, -0.058),
        "Riverside": (-0.022, 0.031), "Mill Creek": (-0.052, -0.081), "Cedar Park": (0.035, 0.064),
        "Fairview": (0.028, 0.168), "Kingsway": (-0.031, 0.082), "Brookside": (-0.094, -0.034),
        "Lakeview": (-0.118, 0.071), "Oak Hill": (0.083, 0.052), "Old Mill": (-0.043, -0.012),
    ]

    static func coordinate(_ name: String) -> CLLocationCoordinate2D {
        if let k = known[name] {
            return CLLocationCoordinate2D(latitude: center.latitude + k.0, longitude: center.longitude + k.1)
        }
        // Anything else: a spot on a ring round the middle, the same one every time for the same name.
        let h = name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFF }
        let a = Double(h % 360) * .pi / 180, r = 0.05 + Double(h % 7) * 0.012
        return CLLocationCoordinate2D(latitude: center.latitude + r * cos(a), longitude: center.longitude + r * 1.4 * sin(a))
    }
}

struct MapPlace: Identifiable, Hashable {
    let name: String
    let n: Int
    var id: String { name }
    var coordinate: CLLocationCoordinate2D { SiteCoordinates.coordinate(name) }
}

enum MapLook: String, CaseIterable, Identifiable {
    case map = "Map", satellite = "Satellite", threeD = "3D"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .map: "map"
        case .satellite: "globe.americas"
        case .threeD: "view.3d"
        }
    }
}

/// The button beside a list of locations that opens the map.
struct MapButton: View {
    let title: String
    let places: [MapPlace]
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "map").font(.system(size: 10.5, weight: .regular))
                Text("Map").ov(12)
            }
            .foregroundStyle(hover ? Ov.text : Ov.text2)
            .padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().fill(.white.opacity(hover ? 0.09 : 0.05)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.09)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("See these on a map")
        .sheet(isPresented: $open) { LocationsMap(title: title, places: places) { open = false } }
    }
}

struct LocationsMap: View {
    let title: String
    let places: [MapPlace]
    let close: () -> Void
    @State private var look: MapLook = .map
    @State private var position: MapCameraPosition = .automatic
    @State private var picked: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var top: Int { max(1, places.map(\.n).max() ?? 1) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Map(position: $position, selection: $picked) {
                ForEach(places) { p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) {
                        Pin(place: p, top: top, on: picked == p.name)
                            .onTapGesture { fly(to: p) }
                    }
                    .annotationTitles(.hidden)
                    .tag(p.name)
                }
            }
            .mapStyle(style)
            .mapControls {
                MapCompass()
                MapZoomStepper()
                MapPitchToggle()
            }
            .ignoresSafeArea()

            list
                .padding(16)
        }
        .overlay(alignment: .top) { header }
        .frame(minWidth: 980, idealWidth: 1080, minHeight: 680, idealHeight: 740)
        .background(Ov.ground.first ?? .black)
        .preferredColorScheme(.dark)
        .onAppear { frameAll(pitch: 0) }
        .onChange(of: look) { _, l in
            if let p = places.first(where: { $0.name == picked }) { fly(to: p) }
            // From high enough to see every location, Maps will hardly tilt, so 3D flies down to the busiest one.
            else if l == .threeD, let busiest = places.max(by: { $0.n < $1.n }) { fly(to: busiest) }
            else { frameAll(pitch: 0) }
        }
        .onChange(of: picked) { _, name in if let p = places.first(where: { $0.name == name }) { fly(to: p) } }
        .onExitCommand { close() }
    }

    private var style: MapStyle {
        switch look {
        case .map: .standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false)
        case .satellite: .hybrid(elevation: .flat, pointsOfInterest: .excludingAll)
        case .threeD: .imagery(elevation: .realistic)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Spacer()
            HStack(spacing: 2) {
                ForEach(MapLook.allCases) { l in
                    Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { look = l } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: l.icon).font(.system(size: 11.5))
                            Text(l.rawValue).ov(12.5, look == l ? .medium : .regular)
                        }
                        .foregroundStyle(look == l ? Ov.text : Ov.text2)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background {
                            if look == l { Capsule().fill(.white.opacity(0.14)).overlay(Capsule().strokeBorder(.white.opacity(0.14))) }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
            Button("Done", action: close)
                .keyboardShortcut(.cancelAction)
                .buttonStyle(OvButtonStyle(primary: false))
        }
        .padding(.horizontal, 16).padding(.top, 14)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).ov(15, .medium).foregroundStyle(Ov.text)
                Text("\(places.count) locations · \(places.reduce(0) { $0 + $1.n }) in all").ov(12).foregroundStyle(Ov.text3)
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(places.sorted { $0.n > $1.n || $0.n == $1.n && $0.name < $1.name }) { p in
                        Button { picked = p.name } label: {
                            HStack(spacing: 10) {
                                Circle().fill(p.n > 0 ? ChartInk.color(0) : Ov.text3.opacity(0.6)).frame(width: 6, height: 6)
                                Text(p.name).ov(13).foregroundStyle(Ov.text).lineLimit(1)
                                Spacer(minLength: 8)
                                Capsule().fill(.white.opacity(0.08)).frame(width: 46, height: 4)
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(ChartInk.color(0)).frame(width: 46 * CGFloat(p.n) / CGFloat(top), height: 4)
                                    }
                                Text("\(p.n)").ov(12.5, .medium, mono: true).foregroundStyle(Ov.text).frame(minWidth: 18, alignment: .trailing)
                            }
                            .padding(.horizontal, 10).frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(picked == p.name ? 0.09 : 0)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 420)
        }
        .frame(width: 260)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(Color(hex: 0x15161A, opacity: 0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
        .padding(.top, 44)
    }

    private func frameAll(pitch: Double) {
        let lats = places.map(\.coordinate.latitude), lons = places.map(\.coordinate.longitude)
        guard let a = lats.min(), let b = lats.max(), let c = lons.min(), let d = lons.max() else { return }
        // The list covers the left quarter of the map, so the middle of the pins sits right of the map's middle:
        // the camera looks a little west of them, and stands a little higher so they all still fit.
        let center = CLLocationCoordinate2D(latitude: (a + b) / 2 + (b - a) * 0.04, longitude: (c + d) / 2 - (d - c) * 0.2)
        let span = max(b - a, (d - c) * 0.7, 0.02)
        let camera = MapCamera(centerCoordinate: center, distance: span * 111_000 * 2.45, heading: pitch > 0 ? 18 : 0, pitch: pitch)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.9)) { position = .camera(camera) }
    }

    private func fly(to p: MapPlace) {
        picked = p.name
        let threeD = look == .threeD
        let camera = MapCamera(centerCoordinate: p.coordinate, distance: threeD ? 2600 : 5200, heading: threeD ? 24 : 0, pitch: threeD ? 64 : 0)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.1)) { position = .camera(camera) }
    }
}

/// A location on the map: a small dark label with its name and number, over a dot. The busier the location, the
/// brighter its ring.
private struct Pin: View {
    let place: MapPlace
    let top: Int
    let on: Bool

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 6) {
                Text(place.name).ov(12, .medium).foregroundStyle(Ov.text)
                if place.n > 0 {
                    Text("\(place.n)").ov(11, .medium, mono: true).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 17)
                        .background(Capsule().fill(ChartInk.color(0)))
                }
            }
            .padding(.leading, 9).padding(.trailing, place.n > 0 ? 4 : 9).frame(height: 25)
            .background(Capsule().fill(Color(hex: 0x17181C, opacity: 0.92)))
            .overlay(Capsule().strokeBorder(on ? ChartInk.color(0) : .white.opacity(0.16), lineWidth: on ? 1.5 : 1))
            .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
            .scaleEffect(on ? 1.08 : 1, anchor: .bottom)
            ZStack {
                Circle().fill(ChartInk.color(0).opacity(place.n > 0 ? 0.25 + 0.3 * Double(place.n) / Double(top) : 0.12)).frame(width: 18, height: 18)
                Circle().fill(place.n > 0 ? ChartInk.color(0) : Ov.text3).frame(width: 7, height: 7)
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.2))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: on)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place.name): \(place.n)")
    }
}
