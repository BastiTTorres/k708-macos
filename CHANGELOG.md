# Cambios

## 0.2.1

- Corregido: al elegir otro GIF, y hasta que terminaba de prepararse, se podía subir el anterior o guardarlo en la
  galería con los datos del nuevo. Ahora la subida y el guardado se bloquean mientras tanto, y se ve que está cargando.
- La galería guarda siempre la imagen que se subió, con el encuadre y el fondo de su vista previa.
- README en inglés y tests automáticos en GitHub.

Los paquetes que se envían al teclado son los mismos que en la 0.2.0.

## 0.2.0

Primera versión pública. Experimental: probada en un solo teclado K708 Pro (`320f:511b`, firmware 1.03) y por cable.

- App para subir imágenes y GIF de hasta 59 frames (59 probados en un teclado real), con vista previa y galería.
- Herramienta de terminal, solo compilando desde el código.
- Solo un proceso puede usar el teclado a la vez.
- La app avisa si el teclado no confirma bien algún paquete.
- Se rechazan los GIF de más de 4096 × 4096.
- Binario para Apple Silicon con firma local, sin notarizar.

Limitaciones: la imagen anterior del teclado se pierde al subir otra, los ajustes no se pueden restaurar desde el
programa y no funciona por 2.4G ni Bluetooth. La lista completa está en el
[README](https://github.com/BastiTTorres/k708-macos/blob/main/README.es.md#limitaciones-actuales).

El protocolo se basa en la documentación de [PeriHub](https://github.com/hex-dump/perihub) (MIT).
