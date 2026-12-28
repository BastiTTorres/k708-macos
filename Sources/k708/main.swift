import Foundation
import K708Core
import K708HID

let usage = """
Uso:
  k708 list                               enumera los dispositivos, sin abrirlos
  k708 read [--save COPIA.json]           lee información, ajustes y batería (solo lectura)
  k708 pattern SALIDA.png|SALIDA.gif      genera la imagen o la animación de prueba
  k708 preview IMAGEN SALIDA [--fit cover|contain|stretch|trim] [--frames N] [--background RRGGBB]
                                          muestra cómo quedaría en 240x135 y RGB565
  k708 plan IMAGEN --backup COPIA.json --out PLAN.txt [--fit ...] [--frames N] [--background RRGGBB]
                                          calcula los paquetes de subida; NO envía nada
  k708 upload IMAGEN --backup COPIA.json --confirm REEMPLAZAR [--fit ...] [--frames N] [--background RRGGBB]
                                          ESCRIBE en el teclado: reemplaza la imagen (no se puede
                                          recuperar) y cambia los ajustes de pantalla y el reloj

IMAGEN puede ser un GIF animado: hasta \(ScreenAnimation.maxFrames) frames, unos 3 s de subida por frame.
"""

/// Separa argumentos posicionales de opciones `--nombre valor`.
func parse(_ args: [String], options allowed: Set<String>) throws -> (positional: [String], options: [String: String]) {
    var positional: [String] = [], options: [String: String] = [:]
    var rest = args[...]
    while let arg = rest.popFirst() {
        guard arg.hasPrefix("--") else { positional.append(arg); continue }
        guard allowed.contains(arg), let value = rest.popFirst() else { throw K708Error("opción inválida: \(arg)\n\(usage)") }
        options[arg] = value
    }
    return (positional, options)
}

func load(_ path: String, _ options: [String: String]) throws -> ScreenAnimation {
    guard let fit = ScreenImage.Fit(rawValue: options["--fit"] ?? "cover") else {
        throw K708Error("--fit debe ser cover, contain, stretch o trim")
    }
    guard let limit = Int(options["--frames"] ?? "\(ScreenAnimation.maxFrames)") else { throw K708Error("--frames debe ser un número") }
    let background = options["--background"].flatMap(ScreenImage.Colour.init(hex:))
    guard (options["--background"] == nil) == (background == nil) else { throw K708Error("--background debe ser RRGGBB") }
    let animation = try ScreenAnimation(contentsOf: URL(fileURLWithPath: path), fit: fit, background: background, limit: limit)
    print("\(animation.frames.count) frame(s)" + (animation.frames.count > 1 ? ", \(animation.interval) ms cada uno" : ""))
    return animation
}

func readKeyboard(save path: String?) throws {
    if let path, FileManager.default.fileExists(atPath: path) {
        throw K708Error("\(path) ya existe; no se sobrescribe una copia")
    }
    let link = try KeyboardLink()
    let infoBytes = try link.read(.deviceInfo)
    let settingsBytes = try link.read(.settings)
    let battery = try link.read(.battery)

    print("info      \(hex(infoBytes))")
    print("ajustes   \(hex(settingsBytes))")
    print("batería   \(hex(battery))")
    let info = try DeviceInfo(infoBytes), settings = try SettingsTable(settingsBytes)
    print("""

        Pantalla:     \(info.screenWidth)x\(info.screenHeight)
        Batería:      \(battery[0]) %
        Iluminación:  modo \(settings.lightingMode), brillo \(settings.brightness), velocidad \(settings.speed)
        Reloj:        \(settings.clockText)
        Imagen (sin verificar): modo \(settings.screenMode), \(settings.frameCount) frames, \
        \(settings.frameInterval) ms; máximo \(info.possibleMaxFrames)
        """)
    if let path {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let snapshot = Snapshot(date: Date(), deviceInfo: infoBytes, settings: settingsBytes, battery: battery)
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: url, options: .withoutOverwriting)
        print("\nCopia guardada en \(path)")
    }
}

func loadBackup(_ path: String) throws -> (info: DeviceInfo, settings: SettingsTable) {
    try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: URL(fileURLWithPath: path))).decoded()
}

func upload(_ animation: ScreenAnimation, backup: String) throws {
    let saved = try loadBackup(backup)
    let link = try KeyboardLink()
    let info = try DeviceInfo(link.read(.deviceInfo)), current = try SettingsTable(link.read(.settings))
    guard info == saved.info, current == saved.settings else {
        throw K708Error("el teclado no coincide con \(backup); guarda una copia nueva con read --save. No se escribió nada.")
    }
    let plan = try UploadPlan(animation, info: info, settings: current,
                              date: Date(), calendar: Calendar(identifier: .gregorian))
    // Cortar a media subida dejaría la pantalla a medias. Ante un fallo la subida ya se detiene sola.
    print("Subiendo. No desconectes el cable; Ctrl-C no actúa hasta terminar.")
    signal(SIGINT, SIG_IGN)
    defer { signal(SIGINT, SIG_DFL) }
    let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                         reason: "Subida al teclado")
    defer { ProcessInfo.processInfo.endActivity(activity) }
    let report = try link.upload(plan) { done, total in
        if done % 1000 == 0 || done == total { print("  \(done)/\(total)") }
    }
    print(String(format: "Subida completa en %.1f s; preparar tardó %.0f ms; respuestas sin eco de datos: %d",
                 report.totalSeconds, report.prepareSeconds * 1000, report.echoMismatches))
    if let note = report.prepareNote { print("Aviso, comando 23: \(note)") }
    let after = try SettingsTable(link.read(.settings))
    print("Ajustes finales: " + (plan.newSettings.isStored(as: after) ? "los esperados"
        : "difieren: " + after.differences(from: plan.newSettings).joined(separator: ", ")))
}

func writePlan(_ animation: ScreenAnimation, backup: String, out: String) throws {
    let (info, settings) = try loadBackup(backup)
    let plan = try UploadPlan(animation, info: info, settings: settings,
                              date: Date(), calendar: Calendar(identifier: .gregorian))
    let lines = plan.steps.enumerated().map { "\($0.offset)\t\($0.element.name)\t\(hex($0.element.packet.bytes))" }
    try (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
    print("""
        \(plan.steps.count) paquetes calculados en \(out). No se envió nada.
        Cambios que haría en la tabla de ajustes:
          \(plan.newSettings.differences(from: plan.originalSettings).joined(separator: "\n  "))
        """)
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    let rest = Array(args.dropFirst())
    switch args.first {
    case "list" where rest.isEmpty:
        let devices = KeyboardLink.describeDevices()
        print(devices.isEmpty ? "No hay dispositivos 320f conectados." : devices.joined(separator: "\n"))
    case "read":
        let (positional, options) = try parse(rest, options: ["--save"])
        guard positional.isEmpty else { throw K708Error(usage) }
        try readKeyboard(save: options["--save"])
    case "pattern" where rest.count == 1:
        let url = URL(fileURLWithPath: rest[0])
        if url.pathExtension.lowercased() == "gif" { try ScreenAnimation.testPattern().write(to: url) }
        else { try ScreenImage.testPattern().writePNG(to: url) }
    case "preview":
        let (positional, options) = try parse(rest, options: ["--fit", "--frames", "--background"])
        guard positional.count == 2 else { throw K708Error(usage) }
        try load(positional[0], options).asDisplayed().write(to: URL(fileURLWithPath: positional[1]))
    case "plan":
        let (positional, options) = try parse(rest, options: ["--fit", "--frames", "--background", "--backup", "--out"])
        guard positional.count == 1, let backup = options["--backup"], let out = options["--out"] else {
            throw K708Error(usage)
        }
        try writePlan(load(positional[0], options), backup: backup, out: out)
    case "upload":
        let (positional, options) = try parse(rest, options: ["--fit", "--frames", "--background", "--backup", "--confirm"])
        guard positional.count == 1, let backup = options["--backup"], options["--confirm"] == "REEMPLAZAR" else {
            throw K708Error(usage)
        }
        try upload(load(positional[0], options), backup: backup)
    default:
        throw K708Error(usage)
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
