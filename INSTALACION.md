# Instalar los parsers en PS Vita

Paquete del **21 de octubre de 2026** para Noboru. Incluye InManga,
HeavenManga, LectorJPG, MangaOni y MangaTV.

Necesitas tener Noboru y VitaShell instalados en tu PS Vita, y conexión a Internet
para consultar las fuentes. Este paquete actualiza los parsers; no instala Noboru.

## Desde un ordenador

1. Abre la [última release](https://github.com/RigleGit/noboru-spanish-parsers/releases/latest).
   Descarga el archivo `noboru-spanish-parsers-2026-10-21.zip` de **Assets**.
   Usa ese archivo, no los enlaces automáticos «Source code» de GitHub.
2. Descomprime el ZIP en el ordenador. Dentro encontrarás una carpeta `parsers/`
   con cinco archivos `.lua`, estas instrucciones y los créditos.
3. Cierra Noboru en la Vita y abre VitaShell. Conecta la consola al ordenador por
   USB o FTP desde VitaShell.
4. Guarda en el ordenador una copia de la carpeta `ux0:data/noboru/parsers/`
   de la Vita, por si quieres volver a los parsers anteriores.
5. Copia los **cinco archivos `.lua` que hay dentro de `parsers/`** del ZIP a
   `ux0:data/noboru/parsers/` en la consola. Sustituye los archivos del mismo nombre.
   Si la unidad USB corresponde a `ux0:`, en el ordenador verás esa ruta como
   `data/noboru/parsers/` dentro de la unidad.
6. Comprueba que no has creado una carpeta adicional `parsers/parsers/`. Los
   archivos `.lua` deben quedar directamente en `ux0:data/noboru/parsers/`.
7. Desconecta la consola de forma segura, abre Noboru y prueba una de las fuentes.

No instales el ZIP como un VPK ni copies los documentos de texto a la carpeta de
parsers. No hace falta borrar favoritos, partidas de lectura ni reinstalar la app.

## Si una fuente falla

Comprueba la conexión de la Vita y que has sustituido los archivos correctos.
Las webs pueden cambiar, bloquear conexiones o tener capítulos que ya no están
disponibles. Que una fuente falle no implica que la instalación esté mal.

Los parsers se comprobaron con búsquedas, capítulos y descargas de imágenes desde
un ordenador. La comprobación final de esta versión en hardware PS Vita queda
pendiente. Este proyecto no ofrece mantenimiento continuo ni soporte garantizado.
