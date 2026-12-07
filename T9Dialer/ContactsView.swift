import PhotosUI
import SwiftUI
import UIKit

/// Contact list (from CNContactStore) with search, detail, call and favorite.
struct ContactsView: View {
    @EnvironmentObject private var contactStore: ContactStore
    @EnvironmentObject private var historyStore: CallHistoryStore

    @State private var searchText = ""

    private var filtered: [AppContact] {
        guard !searchText.isEmpty else { return contactStore.contacts }
        let query = searchText.lowercased()
        let digits = searchText.filter { $0.isNumber }
        // Pure-digit query: use the precomputed T9 index (substring +
        // per-syllable matching), falling back while it is still building.
        if !digits.isEmpty, digits.count == searchText.count {
            let index = contactStore.searchIndex
            if index.count == contactStore.contacts.count {
                return T9Engine.filter(index: index, digits: digits)
            }
            return T9Engine.filter(contacts: contactStore.contacts, digits: digits)
        }
        return contactStore.contacts.filter {
            $0.displayName.lowercased().contains(query)
                || (!$0.nickname.isEmpty && $0.nickname.lowercased().contains(query))
                || (!$0.organisationName.isEmpty && $0.organisationName.lowercased().contains(query))
                || $0.phoneNumbers.contains { $0.contains(searchText) }
                || (!digits.isEmpty && T9Engine.nameMatches(name: $0.fullName, digits: digits))
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if contactStore.authorizationStatus == .denied || contactStore.authorizationStatus == .restricted {
                    ContentUnavailableView(
                        "需要通讯录权限",
                        systemImage: "person.crop.circle.badge.exclamationmark",
                        description: Text("请在“设置 > T9 拨号 > 通讯录”中开启权限，才能查看和搜索联系人。")
                    )
                } else if let error = contactStore.loadError {
                    ContentUnavailableView("无法读取通讯录", systemImage: "exclamationmark.triangle", description: Text(error))
                } else if contactStore.contacts.isEmpty {
                    ContentUnavailableView("没有联系人", systemImage: "person.crop.circle", description: Text("通讯录为空，或尚未授权。"))
                } else {
                    List(filtered) { contact in
                        NavigationLink(destination: ContactDetailView(contact: contact)) {
                            HStack(spacing: 12) {
                                ContactAvatarView(contact: contact, size: 44, editable: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(contact.displayName)
                                    Text(contact.primaryNumber ?? "")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("通讯录")
            .searchable(text: $searchText, prompt: "搜索姓名、拼音或号码")
            .task {
                if contactStore.contacts.isEmpty {
                    await contactStore.requestAccessAndLoad()
                }
            }
            .refreshable {
                contactStore.loadContacts()
            }
        }
    }
}

/// One contact: avatar, all numbers, call, message and favorite actions.
struct ContactDetailView: View {
    let contact: AppContact
    @EnvironmentObject private var contactStore: ContactStore
    @EnvironmentObject private var historyStore: CallHistoryStore
    @EnvironmentObject private var dualSIMStore: DualSIMStore

    /// One-time line guidance sheet (dual SIM), shown after dialling
    /// this contact with a specific line chosen.
    @State private var showingLineGuidance = false
    /// System contact card, opened from the guidance sheet so the user
    /// can set this contact's preferred line once.
    @State private var showingContactCard = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    ContactAvatarView(contact: contact, size: 64, editable: true)
                    Text(contact.displayName)
                        .font(.title2)
                }
            }
            // Per-contact line preference — only when two or more lines
            // are detected. This is a preference, not a guarantee: iOS
            // decides the line actually used.
            if dualSIMStore.hasDualSIM {
                Section("拨打线路") {
                    Picker("拨打线路", selection: Binding(
                        get: { dualSIMStore.override(forContactID: contact.id) },
                        set: { dualSIMStore.setChoice($0, forContactID: contact.id) }
                    )) {
                        Text("自动").tag(LineChoice.auto)
                        Text("主号").tag(LineChoice.primary)
                        Text("副卡").tag(LineChoice.secondary)
                    }
                    .pickerStyle(.segmented)
                    Text(DualSIMCopy.temporaryStrategyNotice)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Section("电话") {
                ForEach(contact.phoneNumbers, id: \.self) { number in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(number)
                            Text(historyStore.isFavorite(contactID: contact.id, number: number) ? "已收藏" : "")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                        Spacer()
                        Button(action: { historyStore.toggleFavorite(contact: contact, number: number) }) {
                            Image(systemName: historyStore.isFavorite(contactID: contact.id, number: number) ? "star.fill" : "star")
                                .foregroundColor(.orange)
                        }
                        .buttonStyle(.borderless)
                        Button(action: {
                            DialHelper.message(number: number)
                        }) {
                            Image(systemName: "message.fill")
                                .foregroundColor(.blue)
                        }
                        .buttonStyle(.borderless)
                        Button(action: {
                            let choice = dualSIMStore.choice(forContactID: contact.id)
                            DialHelper.dial(number: number, name: contact.displayName, line: choice, history: historyStore)
                            if dualSIMStore.consumeGuidance(forContactID: contact.id, choice: choice) {
                                showingLineGuidance = true
                            }
                        }) {
                            Image(systemName: "phone.fill")
                                .foregroundColor(.green)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .navigationTitle(contact.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingLineGuidance) {
            LineGuidanceSheet(contact: contact, choice: dualSIMStore.choice(forContactID: contact.id)) {
                showingLineGuidance = false
                showingContactCard = true
            }
        }
        .sheet(isPresented: $showingContactCard) {
            NavigationStack {
                SystemContactCardSheet(contactID: contact.id)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showingContactCard = false }
                        }
                    }
            }
        }
    }
}

/// Avatar circle for a contact: the user-chosen photo when one was
/// saved, otherwise the first character of the display name (as
/// before).
///
/// When `editable` and no avatar is saved yet, a small camera badge
/// sits at the bottom-right corner of the circle as a hint that it
/// can be tapped; it disappears once an avatar is added. The badge
/// is part of the tappable button, so tapping it opens the same
/// 更换头像 options dialog as tapping the avatar itself.
///
/// Tapping the avatar (when `editable`) offers 更换头像 — pick a photo
/// from the album with PhotosPicker (no full photo-library permission
/// is needed for the picker) — or 移除头像 to go back to the initial.
/// A picked photo is NOT saved directly: a crop sheet opens first
/// (drag to move, pinch to zoom, circular preview), and only the
/// cropped part is saved. The photo is downscaled and saved locally
/// by AvatarStore; it never leaves the device.
///
/// There is deliberately NO WeChat avatar option: WeChat exposes no
/// API for a third-party app to pick a WeChat contact and use their
/// avatar, and iOS sandboxing forbids reading another app's data.
/// Photo album only.
struct ContactAvatarView: View {
    let contact: AppContact
    var size: CGFloat = 64
    var editable: Bool = false

    @State private var image: UIImage?
    @State private var showingOptions = false
    @State private var showingPicker = false
    @State private var selectedItem: PhotosPickerItem?
    /// Photo picked from the album, waiting in the crop sheet.
    @State private var cropTarget: AvatarCropTarget?

    var body: some View {
        Group {
            if editable {
                Button(action: { showingOptions = true }) {
                    ZStack(alignment: .bottomTrailing) {
                        avatarContent
                        // Camera hint, only while no avatar is saved.
                        // Inside the button, so tapping it opens the
                        // same options dialog as tapping the avatar.
                        if image == nil {
                            Image(systemName: "camera.fill")
                                .font(.system(size: size * 0.2, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: size * 0.32, height: size * 0.32)
                                .background(Color.accentColor)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                avatarContent
            }
        }
        .frame(width: size, height: size)
        .task(id: contact.id) {
            image = AvatarStore.loadImage(for: contact.id)
        }
        .onReceive(NotificationCenter.default.publisher(for: .avatarDidChange)) { note in
            if (note.object as? String) == contact.id {
                image = AvatarStore.loadImage(for: contact.id)
            }
        }
        .confirmationDialog("头像", isPresented: $showingOptions, titleVisibility: .visible) {
            Button("更换头像（相册）") { showingPicker = true }
            if image != nil {
                Button("移除头像", role: .destructive) {
                    AvatarStore.deleteAvatar(for: contact.id)
                    image = nil
                }
            }
            Button("取消", role: .cancel) {}
        }
        .photosPicker(isPresented: $showingPicker, selection: $selectedItem, matching: .images)
        .onChange(of: selectedItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let picked = UIImage(data: data) {
                    // Don't save the whole photo: open the crop sheet
                    // and let the user frame the avatar first.
                    cropTarget = AvatarCropTarget(image: picked)
                }
                selectedItem = nil
            }
        }
        .sheet(item: $cropTarget) { target in
            AvatarCropView(image: target.image, contactID: contact.id) {
                cropTarget = nil
            }
        }
    }

    private var avatarContent: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(String(contact.displayName.prefix(1)))
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGray5))
            }
        }
        .clipShape(Circle())
    }
}

#Preview {
    ContactsView()
        .environmentObject(ContactStore())
        .environmentObject(CallHistoryStore())
        .environmentObject(DualSIMStore())
}
