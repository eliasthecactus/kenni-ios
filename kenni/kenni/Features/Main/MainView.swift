import SwiftUI

enum MainTab: Hashable, CaseIterable {
    case people, seal, companies

    var title: String {
        switch self {
        case .people: L("People")
        case .seal: L("My seal")
        case .companies: L("Companies")
        }
    }

    func icon(selected: Bool) -> String {
        switch self {
        case .people: selected ? "person.2.fill" : "person.2"
        case .seal: "lifepreserver"
        case .companies: selected ? "building.2.fill" : "building.2"
        }
    }
}

/// The three parts of the app: the people you check, your own seal, companies.
struct MainView: View {
    @State private var tab: MainTab

    init(tab: MainTab = .people) { _tab = State(initialValue: tab) }

    var body: some View {
        Group {
            switch tab {
            case .people: HomeView(tab: $tab)
            case .seal: MySealView(tab: $tab)
            case .companies: CompaniesView(tab: $tab)
            }
        }
        .sensoryFeedback(.selection, trigger: tab)
    }
}

/// Sits at the bottom of each of the three main screens.
struct MainTabBar: View {
    @Binding var tab: MainTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases, id: \.self) { item in
                let isSelected = item == tab
                Button { tab = item } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.icon(selected: isSelected))
                            .font(.system(size: 21, weight: isSelected ? .bold : .medium))
                            .frame(height: 26)
                        Text(item.title)
                            .font(.kenni(14, isSelected ? .heavy : .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(isSelected ? Color.kenniInk : .kenniSecondary)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityShowsLargeContentViewer()
            }
        }
        // The labels stay one line; long-press shows them large instead.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .background(Color.kenniGround.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Color.kenniLine.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}
