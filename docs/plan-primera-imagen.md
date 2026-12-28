# Registro técnico: primera imagen y animaciones

## Registro del 2026-12-28

Primer intento autorizado: se enviaron `01`, `06` y `02`. La herramienta releyó la tabla y **se detuvo antes de `23`**
porque p[33] devolvió `00` en lugar del `01` enviado; después mandó el `02` de cierre. No se envió `23` ni ningún
dato de imagen. El resto de la tabla se guardó: p[34] pasó de `3b` a `01` y el reloj quedó en hora. Estados en
`capturas/ajustes-originales-2026-12-28.json` y `capturas/ajustes-tras-intento-2026-12-28.json`.

Lectura del resultado: PeriHub solo vio p[33]=`01` en las escrituras previas a una imagen, y `00` en las lecturas que
publica. Encaja con una marca que no se conserva, pero también podría ser una diferencia del firmware 1.03. La
comprobación ahora tolera únicamente ese `00`. Las secciones siguientes describen el estado previo a los intentos.

Segundo intento autorizado: se enviaron `01`, `06`, `02` y `23`. No se reconoció respuesta a `23` en 10 s y la
herramienta se detuvo con un `02`. **No se envió ningún dato de imagen**, pero `23` pudo borrar la imagen guardada. El
teclado siguió respondiendo a las lecturas (`capturas/ajustes-tras-intento-2-2026-12-28.json`).

Causa: k708-lcd-control documenta que la respuesta a `23` es `04 00 00 23`, con
checksum cero, y el filtro la descartaba en silencio. Ahora se acepta solo para `23`, y las cabeceras no reconocidas
del informe 04 aparecen en el error. Además, si `23` no obtiene respuesta a tiempo (hoy, 30 s) se continúa, porque la
app oficial no la espera; un rechazo explícito sí detiene, y el primer bloque de datos exige respuesta.

Tercer intento autorizado: **subida completa** en 3,0 s. Los 1.176 paquetes tuvieron respuesta válida, todos los
bloques repitieron los datos enviados y los ajustes finales son los esperados. `23` respondió en 105 ms y se reconoció
gracias al cambio del filtro, lo que confirma la causa anterior. **Confirmado a la vista:** se ven
la «F» y las esquinas de colores. Tras la subida la pantalla seguía en el reloj; hubo que cambiar de vista en el propio
teclado. Sin confirmar en detalle: posición de cada color y los cuatro bordes del marco. Registro en `capturas/subida-prueba-3-2026-12-28.log`.

## Lo que está comprobado en este teclado

| Dato | Valor | Cómo |
|---|---|---|
| Pantalla | 240 × 135 | bytes 31–32 de la lectura `03` (`f0 87`) |
| Firmware | probablemente 1.03 | bytes 28–29 (`03 01`), igual que la versión USB `0x0103` |
| Pantalla en la tabla `05` | p[33]=`00`, p[34]=`3b` (59), p[43]=`64` (100) | lectura `05` |
| Reloj en la tabla | 2026-05-28 08:18:07, sin avanzar entre lecturas | lectura `05`, dos veces |

El teclado de las capturas de PeriHub tiene `06 02` en los bytes 28–29: **es otra versión de firmware**.

## Qué se enviaría

`k708 plan` calcula 1.176 paquetes, en el orden de las capturas:

1. `01` begin, `06` tabla de ajustes, `02` end.
2. `23` preparar (la respuesta tardó unos 230 ms en la captura; quizá borra memoria flash).
3. 1.171 paquetes `21`: 65.536 bytes, RGB565 big-endian, 64.800 de imagen y 736 de relleno a cero.
4. `02` end.

La tabla se envía completa, como hace la app oficial. Frente a lo leído solo cambian p[33]=`01`, p[34]=`01` y el
reloj, que pasa a la hora actual porque toda escritura `06` lo ajusta.

Reglas del emisor (`k708 upload`):

- Leer la tabla justo antes y abortar si difiere de la copia guardada.
- Tras escribir los ajustes, releerlos y no enviar `23` si no se guardaron (salvo p[33], ver registro).
- Un paquete en vuelo: esperar la respuesta correcta antes del siguiente. Única excepción: `23` (ver registro). Un
  proyecto de terceros avisa de bloqueos si no se leen las respuestas.
- Ante el primer error o timeout: detenerse, enviar un único `02` end e informar. Sin reintentos.
- Una sola subida (la app oficial repitió la suya tres veces).
- Volver a leer la tabla al final y compararla.

## Restauración

| Qué | ¿Se puede recuperar? |
|---|---|
| Tabla de ajustes | En principio, escribiendo los 49 bytes de la copia. **El programa no incluye esa función** y no se ha probado |
| Imagen o animación actual | **No hay forma conocida de leerla ni de respaldarla.** Hay que asumir que se pierde |

Hipótesis: p[34]=59 sería el número de frames de la animación actual. Una imagen de un frame quizá solo pise el
primero, pero `23` podría borrar toda la zona. No se debe contar con recuperarla.

## Riesgos

- **Pérdida de la animación actual**: probable y posiblemente definitiva sin el software oficial.
- **Firmware distinto** al de las capturas: los comandos podrían comportarse de otra forma.
- **Bloqueo temporal**: se esperaría resolverlo desconectando el cable y con el selector en OFF. No está garantizado.
- **Daño persistente**: poco probable con comandos capturados de la app oficial, pero no se puede descartar. No se usa
  ningún comando de firmware ni se escribe la tabla de teclas.
- **Desgaste**: no se sabe si la imagen va a flash; por eso no se harán subidas repetidas.
- **Orientación**: PeriHub solo capturó un rojo sólido. La imagen de prueba lleva una esquina de cada color, un marco
  de 1 píxel y una «F» para detectar giros, espejos, canales cambiados o recortes.

## Fuentes

- [PeriHub](https://github.com/hex-dump/perihub), MIT, commit `13caedf92de16bd79328b427639c8748def74d9d`:
  `docs/protocols/redragon-k708.md` y `evision.md`. Base de todo el protocolo implementado. Los tests copian algunos
  bytes de sus capturas (ver `THIRD-PARTY.md`).
- [Shayan123456/k708-lcd-control](https://github.com/Shayan123456/k708-lcd-control), commit `8a7c29a`: el README dice
  MIT pero no incluye archivo de licencia. Solo se consultó: este repositorio no incluye código ni paquetes suyos, y los
  tests usan capturas de este teclado y de PeriHub. Su último paquete de imagen coincide byte a byte con el calculado
  aquí para un final en ceros. Indica 240 × 136, que este teclado desmiente.
- [mohammedmoaty/redragon-keyboard-software-for-mac](https://github.com/mohammedmoaty/redragon-keyboard-software-for-mac),
  commit `231aa44`: **todos los derechos reservados**. Se leyó su código como referencia y no se copió nada. De ahí
  sale la interpretación sin verificar de p[33] (1 imagen, 2 animación), p[34] (frames), p[43–44] (intervalo) y del
  byte 35 de `03` (máximo de frames).

## GIF animado

**Subida completa el 2026-12-28** (animación de prueba, 8 frames, 400 ms): 9.368 paquetes con respuesta válida en
21,3 s, unos 2,5 s por frame. `23` tardó 1.538 ms, frente a 105 ms con un frame. p[34] y p[43–44] se guardaron; p[33]
volvió a leerse como `00`. **Confirmado a la vista:** se mueve bien. Registro en `capturas/subida-gif-prueba-2026-12-28.log`.


**Segunda animación, el mismo día** (un GIF de terceros que no se incluye, `--fit trim --background 1a1a2e`): 36 frames,
101 ms, 42.136 paquetes con respuesta válida en 96 s. `23` tardó 6,6 s; con 59 frames serían unos 11 s,
y la espera máxima es de 30 s. Registro en `capturas/subida-clawd-2026-12-28.log`.

**Prueba de la versión 0.2.0, el mismo día** (el mismo GIF, desde la terminal): 42.136 paquetes con respuesta válida en
96,2 s, todos con el eco correcto, y ajustes finales esperados. `23` tardó 6,7 s. **Confirmado a la vista:** el GIF se
ve bien. Registro en `capturas/subida-v0.2.0-2026-12-28.log`.

**Subida desde la app publicada, el mismo día** (0.2.0, descargada de la release): 36 frames y 101 ms, con el reloj del
teclado en la hora de la subida. El usuario confirmó que funcionó. Antes ya se había subido un GIF con una compilación
anterior de la app.

**59 frames desde la app 0.2.0, el mismo día** (68 ms por frame): la app terminó con «Listo» y el usuario confirmó que se
ve bien. Tardó unos 3 minutos según las horas de la copia y de la galería, algo más de lo estimado; causa sin investigar.

p[33] no siempre se lee como `00`: después de elegir la vista del GIF en el teclado, p[33] y p[48] pasaron
a `02` por sí solos, y esta vez p[33] se conservó tras la subida. Hipótesis: reflejan la vista activa. El paquete de
animación publicado por k708-lcd-control también lleva `02` en ambos.

- Los frames van seguidos, 65.536 bytes cada uno, en bloques de 56 con offset de 24 bits (byte 7 = parte alta). Un
  test comprueba que son contiguos.
- Ajustes: p[33]=`02`, p[34]=número de frames, p[43–44]=ms por frame. Comprobado con 8 frames de 400 ms
  (`capturas/ajustes-tras-gif-2026-12-28.json`: `08` y `90 01`) y coincide con las otras dos fuentes.
- Límite de 59 frames: los que declaraba p[34] con la animación original. El byte 35 de `03` dice 90, sin comprobar.
- Un solo intervalo para toda la animación. Si el GIF tiene más frames se toma una muestra uniforme.
- Tiempo medido: unos 2,5 s por frame.
