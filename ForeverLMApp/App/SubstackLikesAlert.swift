import SwiftUI

/// Asks which Substack profile's likes to import, from the Substack tab's menu.
struct SubstackLikesAlert: ViewModifier {
    var vm: StudioViewModel
    /// Only the Substack tab presents it; every tab carries the modifier.
    let isOwner: Bool
    @Binding var isPresented: Bool
    @Binding var profile: String

    func body(content: Content) -> some View {
        content.alert("Import Your Substack Likes", isPresented: Binding(
            get: { isOwner && isPresented },
            set: { isPresented = $0 }
        )) {
            TextField("Profile", text: $profile, prompt: Text("@name"))
            Button("Cancel", role: .cancel) { }
            Button("Import") {
                let typed = profile
                Task { await vm.setSubstackLikesProfile(typed) }
            }
            .disabled(profile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("ForeverLM adds what your public profile likes, from the last 30 days on. Substack has no official way to do this and its terms don't allow automatic reading, so it can stop working.")
        }
    }
}
