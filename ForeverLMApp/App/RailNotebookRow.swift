// Dragging a notebook.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// A notebook's drag, out of the canvas add box.
func notebookDragProvider(for transfer: StudioNotebookTransfer, title: String) -> NSItemProvider {
    let provider = NSItemProvider()
    if let data = try? JSONEncoder().encode(transfer) {
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.studioNotebook.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(data, nil)
            return nil
        }
    }
    provider.suggestedName = title
    return provider
}
