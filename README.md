# K708 para macOS

App nativa para poner **imágenes y GIF en la pantalla del Redragon K708 Pro** (`320f:511b`) desde un Mac, sin Windows.

*Native macOS app to upload pictures and animated GIFs to the Redragon K708 Pro keyboard screen. The interface and the
docs are in Spanish.*

![Ventana de la app con vista previa y galería](docs/captura.png)

- Vista previa animada, con los colores y el tamaño reales de la pantalla (240 × 135).
- Cuatro encuadres, incluido el recorte automático de bordes vacíos, y color de fondo.
- Galería para volver a una imagen anterior con un clic.
- También hay una herramienta de terminal.

## Antes de usarla

> **Proyecto experimental y no oficial, sin relación con Redragon. Úsalo bajo tu responsabilidad.**

- **La imagen que hay en el teclado se pierde** al subir otra. No se conoce forma de leerla ni de respaldarla.
- Solo se ha probado en **un teclado**, con firmware 1.03 y por cable. Lo más largo comprobado son 36 frames; la app
  admite hasta 59.
- Subir una imagen también cambia los ajustes de pantalla y **pone en hora el reloj del teclado**.
- Se guarda una copia de los ajustes, pero **el programa no puede restaurarla**: sirve solo como registro.
- Una subida interrumpida puede dejar la pantalla a medias. No desconectes el cable mientras dura.
- No se sabe si la imagen se guarda en memoria flash, así que conviene no subir imágenes sin necesidad.
- No envía comandos de firmware ni de asignación de teclas.

## Instalación

La app está compilada para macOS 13 o posterior, pero solo se ha probado en macOS 26 con Apple Silicon.

### Descargar (Apple Silicon)

1. Baja `K708-<versión>-arm64.zip` y su `.sha256` desde
   [Releases](https://github.com/BastiTTorres/k708-macos/releases).
2. Comprueba la descarga con `shasum -a 256 -c K708-*-arm64.zip.sha256`, descomprime y mueve `K708.app` a Aplicaciones.
3. Ábrela. **No está notarizada por Apple**, así que macOS la bloqueará la primera vez: ve a Ajustes del Sistema ›
   Privacidad y seguridad y pulsa «Abrir igualmente». No hace falta desactivar Gatekeeper. Si prefieres no confiar en un
   binario sin notarizar, compílala tú.

### Compilar

Hacen falta las Command Line Tools (`xcode-select --install`). Probado con Swift 6.3.

```sh
git clone https://github.com/BastiTTorres/k708-macos.git
cd k708-macos
make app
open build/K708.app
```

### Primer uso

Conecta el teclado con su cable y pon el selector 2.4G/OFF/BT en OFF. La app pedirá **Monitorización de entrada**:
actívala y vuelve a abrirla. La firma es local, así que macOS puede volver a pedir el permiso con cada versión o cada
vez que recompiles.

Después de subir una imagen, elige la vista de imagen en el teclado con la perilla si sigue mostrando el reloj.

## Privacidad

macOS agrupa el canal de la pantalla con el teclado, y por eso exige ese permiso. Al abrirlo también llegan informes de
teclas: el programa los descarta por su identificador, borra el buffer y no los guarda ni los muestra. No abre el
teclado en exclusiva y no usa la red.

La app guarda en `~/Library/Application Support/K708` la galería y una copia de los ajustes del teclado antes de cada
subida.

## Terminal

`read` y `upload` necesitan **Monitorización de entrada** para la app de terminal que uses. Ese permiso alcanza a todo lo
que ejecutes en ella; puedes quitarlo al terminar.

```sh
swift build
.build/debug/k708 list                                       # enumera, sin abrir el teclado
.build/debug/k708 read --save copia.json                     # lee ajustes y batería
.build/debug/k708 preview anim.gif vista.gif --fit trim      # vista previa, sin teclado

# ESCRIBE en el teclado. La copia debe coincidir con su estado actual.
.build/debug/k708 upload anim.gif --fit trim --background 1a1a2e --backup copia.json --confirm REEMPLAZAR
```

## Cómo funciona

- Un solo paquete en vuelo, y se comprueba cada respuesta.
- Solo un proceso puede usar el teclado a la vez.
- Los ajustes se releen antes del comando que podría borrar la imagen.
- Al primer error se detiene, salvo que falte la respuesta al comando que prepara la pantalla, que la app oficial tampoco
  espera. Nunca reintenta.

El protocolo, las pruebas y lo que sigue sin saberse están en
[docs/plan-primera-imagen.md](docs/plan-primera-imagen.md).

| Carpeta | Contenido |
|---|---|
| `Sources/K708Core` | Paquetes, ajustes, conversión de imagen y plan de subida. Sin hardware |
| `Sources/K708HID` | Comunicación con el teclado (IOKit) |
| `Sources/K708App` | App SwiftUI |
| `Sources/k708` | Herramienta de terminal |
| `capturas` | Respuestas guardadas durante las pruebas, sin información de teclas |
| `k708probe.c` | Primer prototipo, solo de lectura |

`make test` ejecuta los tests, que no necesitan teclado.

## Limitaciones actuales

- Solo funciona por cable y con el modelo `320f:511b`, no con el receptor 2.4G ni por Bluetooth.
- Hasta 59 frames, con 36 como máximo comprobado. Si el GIF tiene más, se toma una muestra uniforme.
- Un solo intervalo para toda la animación, y GIF de hasta 4096 × 4096.
- Los `.webp` animados se ven como imagen fija.
- No se puede leer la imagen del teclado ni restaurar los ajustes desde una copia.
- El día de la semana del reloj no está comprobado en domingo.
- La versión 0.2.0 se probó en el teclado desde la terminal; la app usa el mismo código de subida.
- El binario no está notarizado y es solo para Apple Silicon. En Intel no se ha probado compilarla.

## Licencia y créditos

Código bajo licencia [MIT](LICENSE).

El protocolo se basa en la documentación de [PeriHub](https://github.com/hex-dump/perihub) (MIT). Las demás fuentes
consultadas están en el registro técnico y las licencias, en [THIRD-PARTY.md](THIRD-PARTY.md).
