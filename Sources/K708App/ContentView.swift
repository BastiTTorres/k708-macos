import K708Core
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var choosingFile = false
    @State private var confirming = false
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KeyboardStatus(model: model)
            screen
            options.disabled(model.isUploading)
            if !model.gallery.items.isEmpty || model.galleryError != nil {
                GalleryStrip(model: model).disabled(model.isUploading)
            }
            Divider()
            footer
        }
        .padding(20)
        .frame(width: 520)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.gif, .image]) { result in
            if case .success(let url) = result { model.open(url) }
        }
        .confirmationDialog("¿Reemplazar la imagen del teclado?", isPresented: $confirming) {
            Button("Reemplazar", role: .destructive) { model.startUpload() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("La imagen actual no se puede recuperar desde el teclado. No desconectes el cable durante la subida "
                + "(\(duration(model.estimatedSeconds))).")
        }
    }

    private var screen: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.black)
            if let preview = model.preview {
                AnimatedPreview(preview: preview).opacity(model.isLoading ? 0.3 : 1)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 36))
                    Text("Arrastra aquí un GIF o una imagen").font(.headline)
                    if let error = model.loadError {
                        Text(error).font(.callout).foregroundStyle(.orange).multilineTextAlignment(.center)
                    }
                    Button("Elegir archivo…") { choosingFile = true }
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding()
            }
            if model.isLoading { ProgressView().controlSize(.large).accessibilityLabel("Preparando la vista previa") }
        }
        .frame(width: 480, height: 270)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(dropTargeted ? Color.accentColor : .gray.opacity(0.4), lineWidth: dropTargeted ? 3 : 1))
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, !model.isUploading else { return false }
            model.open(url)
            return true
        } isTargeted: { dropTargeted = $0 }
        .accessibilityLabel("Vista previa de la pantalla del teclado")
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Encuadre", selection: $model.fit) {
                Text("Llenar").tag(ScreenImage.Fit.cover)
                Text("Recortar bordes").tag(ScreenImage.Fit.trim)
                Text("Completa").tag(ScreenImage.Fit.contain)
                Text("Estirar").tag(ScreenImage.Fit.stretch)
            }
            .pickerStyle(.segmented)
            HStack {
                Toggle("Color de fondo", isOn: Binding(
                    get: { model.background != nil },
                    set: { model.background = $0 ? Color(red: 0x1A / 255, green: 0x1A / 255, blue: 0x2E / 255) : nil }))
                if model.background != nil {
                    ColorPicker("Color de fondo", selection: Binding(
                        get: { model.background ?? .black }, set: { model.background = $0 }), supportsOpacity: false)
                        .labelsHidden()
                }
                Spacer()
                if model.isLoading {
                    Text("Preparando…").foregroundStyle(.secondary)
                } else if let a = model.preview?.animation {
                    Text(a.frames.count == 1 ? "Imagen fija"
                        : "\(a.frames.count) frames · \(a.interval) ms · \(duration(model.estimatedSeconds)) de subida")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            switch model.upload {
            case .idle:
                Spacer()
            case .running(let done, let total):
                ProgressView(value: Double(done), total: Double(total)) {
                    Text("Subiendo… no desconectes el cable")
                }
            case .finished(let note):
                Label(note ?? "Listo. Si ves otra vista, elige la de imagen con la perilla.",
                      systemImage: note == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(note == nil ? .green : .orange)
                Spacer()
            case .failed(let message):
                Label("Se detuvo la subida: \(message)", systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red).textSelection(.enabled)
                Spacer()
            }
            if model.preview != nil {
                Button { model.saveToGallery() } label: { Image(systemName: "square.and.arrow.down") }
                    .help("Guardar en la galería sin subir").accessibilityLabel("Guardar en la galería")
                    .disabled(!model.canSave)
                Button("Elegir otro…") { choosingFile = true }.disabled(model.isUploading)
            }
            Button("Subir al teclado…") { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canUpload)
        }
    }

    private func duration(_ seconds: Int) -> String {
        seconds < 60 ? "unos \(seconds) s" : "unos \(seconds / 60) min \(seconds % 60) s"
    }
}

private struct KeyboardStatus: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            switch model.keyboard {
            case .checking:
                Label("Buscando el teclado…", systemImage: "keyboard")
            case .disconnected:
                Label("Conecta el K708 Pro con su cable y pon el selector en OFF", systemImage: "cable.connector.slash")
            case .needsPermission:
                VStack(alignment: .leading, spacing: 6) {
                    Label("Falta el permiso Monitorización de entrada", systemImage: "lock.fill").font(.headline)
                    Text("macOS trata el canal de la pantalla como parte del teclado. La app descarta las pulsaciones "
                        + "y no las guarda. Después de activarlo, cierra y vuelve a abrir la app.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Dar permiso…") { model.requestPermission() }
                }
            case .ready:
                Label("K708 Pro conectado", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            if case .ready(let battery) = model.keyboard {
                Label("\(battery) %", systemImage: "battery.100").foregroundStyle(.secondary)
            }
            Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help("Volver a comprobar").disabled(model.isUploading)
        }
    }
}

/// Lo guardado, de más reciente a más antiguo. Un clic lo carga con su encuadre y su fondo.
private struct GalleryStrip: View {
    @ObservedObject var model: AppModel
    @State private var removing: GalleryItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Galería").font(.headline)
            if let error = model.galleryError { Text(error).font(.callout).foregroundStyle(.orange) }
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(model.gallery.items) { item in
                        Button { model.open(item) } label: { thumbnail(item) }
                            .buttonStyle(.plain)
                            .help(item.name)
                            .contextMenu { Button("Quitar de la galería…", role: .destructive) { removing = item } }
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .confirmationDialog("¿Quitar «\(removing?.name ?? "")» de la galería?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { item in
            Button("Quitar", role: .destructive) { model.remove(item) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Se borra la copia de la app. Tu archivo original y la pantalla del teclado no cambian.")
        }
    }

    private func thumbnail(_ item: GalleryItem) -> some View {
        VStack(spacing: 4) {
            Group {
                if let image = NSImage(contentsOf: model.gallery.thumbnailURL(of: item)) {
                    Image(nsImage: image).resizable()
                } else {
                    Color.gray.opacity(0.3)
                }
            }
            .frame(width: 104, height: 58.5)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.gray.opacity(0.4)))
            Text(item.name).font(.caption).lineLimit(1).truncationMode(.middle).frame(width: 104)
        }
        .contentShape(Rectangle())
    }
}

/// Reproduce los frames al ritmo que tendrá el teclado, con los píxeles sin suavizar.
private struct AnimatedPreview: View {
    let preview: AppModel.Preview

    var body: some View {
        TimelineView(.periodic(from: .now, by: Double(preview.animation.interval) / 1000)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate * 1000) / preview.animation.interval
            Image(decorative: preview.images[step % preview.images.count], scale: 1)
                .resizable().interpolation(.none)
        }
    }
}
