import AutoWallpaperCore
import SwiftUI

struct SystemWallpaperPickerSheet: View {
    let existingPaths: Set<String>
    let onAdd: ([WallpaperItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var entries: [SystemWallpaperEntry] = []
    @State private var selectedCategory: SystemWallpaperCategory? = nil
    @State private var searchText: String = ""
    @State private var selectedPaths: Set<String> = []
    @State private var isLoading: Bool = true

    private let columns = [
        GridItem(.adaptive(minimum: 130, maximum: 160), spacing: 12)
    ]

    private var filteredEntries: [SystemWallpaperEntry] {
        entries.filter { entry in
            if let selectedCategory, entry.category != selectedCategory {
                return false
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                return entry.name.localizedCaseInsensitiveContains(query)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Label(L10n.t("sysPicker.title"), systemImage: "macwindow.on.rectangle")
                    .font(.headline)
                Spacer()
                Text(L10n.f("sysPicker.totalCount", entries.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Filter & Search Bar
            HStack(spacing: 10) {
                Picker("", selection: $selectedCategory) {
                    Text(L10n.t("sysPicker.all")).tag(SystemWallpaperCategory?.none)
                    ForEach(SystemWallpaperCategory.allCases) { category in
                        Text(category.displayName).tag(SystemWallpaperCategory?.some(category))
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(maxWidth: 360)

                Spacer(minLength: 8)

                TextField(L10n.t("sysPicker.searchPlaceholder"), text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            // Grid Content
            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(L10n.t("sysPicker.scanning"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo.slash")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(L10n.t("sysPicker.empty"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(filteredEntries) { entry in
                            entryCard(entry)
                        }
                    }
                    .padding(16)
                }
            }

            Divider()

            // Footer
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.f("sysPicker.selectedCount", selectedPaths.count))
                        .font(.callout.weight(.medium))
                    Text(L10n.t("sysPicker.footnote"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button(L10n.t("sysPicker.selectAll")) {
                    for entry in filteredEntries where !existingPaths.contains(entry.path) {
                        selectedPaths.insert(entry.path)
                    }
                }
                .controlSize(.small)
                .buttonStyle(.bordered)

                if !selectedPaths.isEmpty {
                    Button(L10n.t("sysPicker.deselectAll")) {
                        selectedPaths.removeAll()
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }

                Button(L10n.t("action.cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.f("sysPicker.addSelected", selectedPaths.count)) {
                    let chosen = entries
                        .filter { selectedPaths.contains($0.path) }
                        .map { WallpaperItem(path: $0.path) }
                    onAdd(chosen)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedPaths.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .frame(width: 740, height: 540)
        .task {
            let discovered = await Task.detached(priority: .userInitiated) {
                SystemWallpaperCatalog.discoverAll()
            }.value
            self.entries = discovered
            self.isLoading = false
        }
    }

    private func entryCard(_ entry: SystemWallpaperEntry) -> some View {
        let alreadyAdded = existingPaths.contains(entry.path)
        let isSelected = selectedPaths.contains(entry.path)

        return Button {
            guard !alreadyAdded else { return }
            if isSelected {
                selectedPaths.remove(entry.path)
            } else {
                selectedPaths.insert(entry.path)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    WallpaperThumbnailView(path: entry.previewPath, maxPixelSize: 280)
                        .frame(height: 86)
                        .frame(maxWidth: .infinity)

                    if alreadyAdded {
                        Text(L10n.t("sysPicker.badge.added"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.85), in: Capsule())
                            .padding(5)
                    } else if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(5)
                    } else if entry.isDynamic {
                        Text(L10n.t("sysPicker.badge.dynamic"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .padding(5)
                    }
                }

                Text(entry.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(alreadyAdded ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .opacity(alreadyAdded ? 0.65 : 1.0)
    }
}
