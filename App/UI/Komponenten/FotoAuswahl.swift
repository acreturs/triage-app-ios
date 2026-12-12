import PhotosUI
import SwiftUI
import UIKit

/// Kamera als SwiftUI-View (UIImagePickerController). Liefert das Foto bereits verkleinert als JPEG.
/// Voraussetzung in Info.plist: `NSCameraUsageDescription`.
struct KameraAufnahme: UIViewControllerRepresentable {
    var fertig: (Data?) -> Void

    static var verfuegbar: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeCoordinator() -> Koordinator { Koordinator(fertig: fertig) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Koordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let fertig: (Data?) -> Void
        init(fertig: @escaping (Data?) -> Void) { self.fertig = fertig }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let bild = info[.originalImage] as? UIImage
            fertig(bild.flatMap { FotoHelfer.verkleinertesJPEG($0, maxKante: 1600) })
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            fertig(nil)
        }
    }
}

enum FotoHelfer {
    /// Längste Kante höchstens `maxKante` Pixel, JPEG – hält die Datenbank klein (Foto dient der Wiedererkennung).
    static func verkleinertesJPEG(_ bild: UIImage, maxKante: CGFloat) -> Data? {
        let laengste = max(bild.size.width, bild.size.height)
        guard laengste > 0 else { return nil }
        let faktor = min(1, maxKante / laengste)
        let ziel = CGSize(width: (bild.size.width * faktor).rounded(), height: (bild.size.height * faktor).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let neu = UIGraphicsImageRenderer(size: ziel, format: format).image { _ in
            bild.draw(in: CGRect(origin: .zero, size: ziel))
        }
        return neu.jpegData(compressionQuality: 0.8)
    }

    static func verkleinertesJPEG(daten: Data) -> Data? {
        UIImage(data: daten).flatMap { verkleinertesJPEG($0, maxKante: 1600) }
    }
}

/// Foto-Abschnitt: Vorschau, „Kamera“, „Aus Fotos“, „Entfernen“.
struct FotoAbschnitt: View {
    @Binding var foto: Data?

    @State private var kameraOffen = false
    @State private var auswahl: PhotosPickerItem?
    @State private var entfernenFragen = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Abstand.m) {
            if let foto, let bild = UIImage(data: foto) {
                Image(uiImage: bild)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 320)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.eckeKlein, style: .continuous))
                    .accessibilityLabel("Foto des Patienten")
            }

            HStack(spacing: Theme.Abstand.s) {
                if KameraAufnahme.verfuegbar {
                    Button {
                        kameraOffen = true
                    } label: {
                        Label("Kamera", systemImage: "camera.fill")
                    }
                    .buttonStyle(RahmenKnopfStil(minHoehe: Theme.nebenZiel))
                }
                PhotosPicker(selection: $auswahl, matching: .images) {
                    Label("Aus Fotos", systemImage: "photo.on.rectangle")
                        .font(Theme.knopf)
                        .foregroundStyle(Theme.tinte)
                        .padding(.horizontal, Theme.Abstand.m)
                        .frame(maxWidth: .infinity, minHeight: Theme.nebenZiel)
                        .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                                .strokeBorder(Theme.tinte, lineWidth: 2)
                        )
                }
                .buttonStyle(.plain)
            }

            if foto != nil {
                Button(role: .destructive) {
                    entfernenFragen = true
                } label: {
                    Label("Foto entfernen", systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderless)
            }
        }
        .fullScreenCover(isPresented: $kameraOffen) {
            KameraAufnahme { daten in
                if let daten { foto = daten }
                kameraOffen = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: auswahl) { _, neu in
            guard let neu else { return }
            Task {
                if let roh = try? await neu.loadTransferable(type: Data.self),
                   let klein = FotoHelfer.verkleinertesJPEG(daten: roh) {
                    foto = klein
                }
                auswahl = nil
            }
        }
        .confirmationDialog("Foto entfernen?", isPresented: $entfernenFragen, titleVisibility: .visible) {
            Button("Foto entfernen", role: .destructive) { foto = nil }
            Button("Abbrechen", role: .cancel) {}
        }
    }
}
