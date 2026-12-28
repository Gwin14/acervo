import AcervoDesign
import AcervoKit
import PhotosUI
import SwiftUI

/// Lets the person replace a cover they do not like.
struct CoverPicker: View {
    let item: Item
    @Environment(AppModel.self) private var app

    var body: some View {
        Button("Usar imagem copiada como capa", systemImage: "photo.on.rectangle") {
            #if os(iOS)
            let data = UIPasteboard.general.image?.jpegData(compressionQuality: 0.92)
            #else
            let data = NSPasteboard.general.data(forType: .png) ?? NSPasteboard.general.data(forType: .tiff)
            #endif
            guard let data else { app.show(Toast(text: String(localized: "Copie uma imagem primeiro"))); return }
            app.library.replaceCover(data, on: item)
            CardModel.forget(item.id)
            NotificationCenter.default.post(name: .acervoCoverChanged, object: item.id)
            Haptic.success.play()
        }
    }
}
