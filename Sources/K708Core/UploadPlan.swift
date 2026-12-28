import Foundation

/// Secuencia de subida de una imagen o animación y las reglas para enviarla.
/// Es la única vía de escritura: `Packet` no se puede construir fuera de este módulo.
public struct UploadPlan {
    public struct Step: Equatable {
        public let name: String
        public let packet: Packet
    }

    public let steps: [Step]
    public let originalSettings: SettingsTable
    public let newSettings: SettingsTable

    /// Orden de las capturas: 01, 06, 02, luego 23, los bloques 21 y 02.
    public init(_ animation: ScreenAnimation, info: DeviceInfo, settings: SettingsTable,
                date: Date, calendar: Calendar) throws {
        guard info.vendorID == 0x320F, info.productID == 0x511B else {
            throw K708Error("la copia no es de un K708 Pro por cable")
        }
        guard info.screenWidth == ScreenImage.width, info.screenHeight == ScreenImage.height else {
            throw K708Error("pantalla \(info.screenWidth)x\(info.screenHeight), se esperaba 240x135")
        }
        guard animation.frames.count <= max(1, info.possibleMaxFrames) else {
            throw K708Error("\(animation.frames.count) frames; el teclado declara \(info.possibleMaxFrames) como máximo")
        }
        originalSettings = settings
        newSettings = settings.prepared(for: animation, at: date, calendar: calendar)

        let begin = Step(name: "begin", packet: Packet(command: 0x01, count: 0))
        let end = Step(name: "end", packet: Packet(command: 0x02, count: 0))
        let data = animation.encoded()
        let chunks = stride(from: 0, to: data.count, by: Packet.maxData).map { offset -> Step in
            let chunk = Array(data[offset..<min(offset + Packet.maxData, data.count)])
            return Step(name: "data", packet: Packet(command: 0x21, count: chunk.count, offset: offset, data: chunk))
        }
        steps = [
            begin,
            Step(name: "settings", packet: Packet(command: 0x06, count: SettingsTable.size, data: newSettings.bytes)),
            end,
            Step(name: "prepare", packet: Packet(command: 0x23, count: 0)),
        ] + chunks + [end]
    }

    public struct Report {
        public var prepareSeconds: TimeInterval = 0
        public var totalSeconds: TimeInterval = 0
        /// Qué pasó si `23` no obtuvo una respuesta reconocida.
        public var prepareNote: String?
        /// Bloques cuya respuesta fue correcta pero no repitió los datos enviados.
        public var echoMismatches = 0
    }

    /// Envía el plan una vez, con un solo paquete en vuelo. `send` devuelve los datos de la respuesta ya validada.
    /// Al primer fallo envía un único `end` y lanza el error. Nunca reintenta.
    public func run(send: (Packet, TimeInterval) throws -> [UInt8],
                    progress: (Int, Int) -> Void = { _, _ in }) throws -> Report {
        var report = Report()
        let start = Date()
        for (index, step) in steps.enumerated() {
            do {
                if step.name == "prepare" {
                    // Última salida antes del comando que podría borrar la imagen actual.
                    let stored = try send(ReadRequest.settings.packet, 2)
                    guard try newSettings.isStored(as: SettingsTable(stored)) else {
                        throw K708Error("los ajustes releídos no coinciden: \(hex(stored))")
                    }
                }
                let sent = Date()
                if step.name == "prepare" {
                    // La app oficial no espera esta respuesta, así que su ausencia no es un fallo. Un rechazo sí.
                    // El primer bloque de datos exige respuesta: si el teclado no sigue, se detiene ahí.
                    do { _ = try send(step.packet, 30) } catch let error as NoReply { report.prepareNote = "\(error)" }
                    report.prepareSeconds = Date().timeIntervalSince(sent)
                    progress(index + 1, steps.count)
                    continue
                }
                let echo = try send(step.packet, 5)
                if echo != Array(step.packet.bytes[8..<(8 + step.packet.count)]) { report.echoMismatches += 1 }
            } catch {
                if step.packet != steps.last?.packet { _ = try? send(steps[steps.count - 1].packet, 2) }
                throw K708Error("detenido en el paquete \(index) (\(step.name)): \(error)")
            }
            progress(index + 1, steps.count)
        }
        report.totalSeconds = Date().timeIntervalSince(start)
        return report
    }
}
