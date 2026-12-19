import SwiftUI
import WayDomain
import WayTmap

struct PlaceSearchView: View {
  let title: String
  let places: any PlaceRepository
  let onPick: (Place) -> Void
  @State private var query = ""
  @State private var results: [Place] = []
  @State private var searching = false
  @Environment(\.dismiss) private var dismiss

  static let debounceNanos: UInt64 = 300_000_000

  var body: some View {
    List {
      Section {
        ForEach(results, id: \.id) { place in
          Button {
            onPick(place)
            dismiss()
          } label: {
            VStack(alignment: .leading) {
              Text(place.name)
              if !place.address.isEmpty {
                Text(place.address).font(.footnote).foregroundStyle(.secondary)
              }
            }
          }
        }
      } footer: {
        if results.contains(where: TmapPlaceRepository.isTmap) {
          Text(TmapAttribution.places)
        }
      }
    }
    .overlay {
      if results.isEmpty && !searching {
        ContentUnavailableView(query.isEmpty ? "장소 이름이나 주소를 입력해 주세요" : "찾는 장소가 없어요", systemImage: "magnifyingglass")
      }
    }
    .navigationTitle(title)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "장소 검색")
    .task(id: query) {
      try? await Task.sleep(nanoseconds: Self.debounceNanos)
      guard !Task.isCancelled else { return }
      searching = true
      let found = await places.search(query)
      guard !Task.isCancelled else { return }
      results = found
      searching = false
    }
  }
}
