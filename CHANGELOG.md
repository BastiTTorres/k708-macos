# Cambios

## 0.2.0

Primera versión pública. Experimental: probada en un solo teclado K708 Pro (`320f:511b`, firmware 1.03) y por cable.

- App para subir imágenes y GIF de hasta 59 frames (36 comprobados), con vista previa y galería.
- Herramienta de terminal, solo compilando desde el código.
- Solo un proceso puede usar el teclado a la vez.
- La app avisa si el teclado no confirma bien algún paquete.
- Se rechazan los GIF de más de 4096 × 4096.
- Binario para Apple Silicon con firma local, sin notarizar.

Limitaciones: la imagen anterior del teclado se pierde al subir otra, los ajustes no se pueden restaurar desde el
programa y no funciona por 2.4G ni Bluetooth. La lista completa está en el
[README](https://github.com/BastiTTorres/k708-macos#limitaciones-actuales).

El protocolo se basa en la documentación de [PeriHub](https://github.com/hex-dump/perihub) (MIT).
