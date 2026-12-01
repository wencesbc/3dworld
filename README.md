# 3dworld

Por **Wenceslao Bernardez (ValaV)**.

Experimento: planetas procedurales a escala 1:1, generados a partir de una semilla, en Godot 4.

La semilla decide la estrella, la órbita y la masa. De ahí salen la gravedad, el campo magnético, la atmósfera, la temperatura y los líquidos, y de ellos el relieve, el clima y la vegetación.

## Qué incluye

- **Física del sistema:** estrella única (clases M, K, G, F y A), distancia, gravedad, rotación, inclinación del eje, campo magnético y atmósfera. Son modelos simplificados, no una simulación.
- **Lunas y anillos:** el número de lunas depende del espacio gravitatorio del planeta (esfera de Hill) y sus periodos de la ley de Kepler; se ven en el cielo con su fase. Los planetas masivos y fríos tienen más a menudo anillos, que proyectan sombra.
- **Terreno:** continentes, cordilleras, fosas, valles, volcanes, cañones y cráteres, según el tipo de planeta. El relieve proyecta sombras que siguen la hora del día.
- **Agua:** mares, ríos y lagos; agua, hielo o metano según presión y temperatura.
- **Vida:** biomas por temperatura y humedad, y especies de plantas propias de cada planeta (la gravedad alta produce plantas bajas y robustas).
- **Bioquímicas:** la vida no es solo carbono y oxígeno. Según el disolvente líquido, la temperatura y la energía disponible, un planeta puede tener vida de carbono sin oxígeno (tapetes microbianos y estromatolitos, sin animales), de amoníaco (animales ciegos que se orientan por ecos, con caparazón), de metano a −180 °C (crecimiento lento y frágil, bioluminiscencia), de silicio en mundos ardientes (bosques de cristal) o flotante en la capa templada de las nubes de un mundo infernal. El selector junto a «Con vida (J)» busca una concreta.
- **Otros sentidos:** donde la física impide ver (aire denso, poca luz), `0` cambia a infrarrojo térmico o a ecos, como percibirían los animales de ese planeta; el panel Vida dice cuál usan.
- **Fauna:** cinco nichos (pastadores en manada, corredores, ramoneadores, cazadores y voladores) con cuerpos que salen de la física: la gravedad fija el tamaño, el grosor y el número de patas; el aire y la gravedad deciden si se puede volar y el tamaño de las alas; el frío da cuerpos más voluminosos y claros; una estrella tenue, ojos grandes y pelajes oscuros. Pastan, deambulan y huyen de quien va a pie.
- **Cielo:** dispersión atmosférica, nubes, día y noche, estaciones, lluvia, nieve, tormentas y polvo. La lluvia moja el suelo y la nieve se acumula y se derrite.
- **Vistas:** globo tipo Google Earth, vista a pie con buceo, y miniglobo con brújula.
- **Presets:** Tierra, Marte, Venus, Mercurio, Luna y Titán. Su física usa valores reales aproximados y su relieve está calibrado a mano; la geografía es procedural.

## Requisitos

- [Godot 4.7.2, versión .NET](https://godotengine.org/download). La versión estándar no puede ejecutar el proyecto: si la usas, muestra un aviso y no genera nada.
- [SDK de .NET 10](https://dotnet.microsoft.com/download).

Funciona en macOS, Windows y Linux. Probado en macOS (Apple M4 Pro) y Linux (CachyOS, NVIDIA RTX 3080 Ti, Vulkan).

## Ejecutar

Con el editor: abre `project.godot` en Godot .NET y pulsa F5. El editor compila el C# solo.

Desde la terminal, primero indica dónde está Godot .NET:

| Sistema | Ejecutable |
|---|---|
| macOS | `/Applications/Godot_mono.app/Contents/MacOS/Godot` |
| Windows | `Godot_v4.7.2-stable_mono_win64.exe` (en la carpeta donde lo descomprimiste) |
| Linux (descarga oficial) | `Godot_v4.7.2-stable_mono_linux.x86_64` |
| Arch / CachyOS | `godot-mono` (paquete `godot-mono`; ojo, `godot` es la versión sin .NET) |

macOS y Linux (bash/zsh):

```bash
git clone https://github.com/wencesbc/3dworld.git
cd 3dworld
GODOT=/Applications/Godot_mono.app/Contents/MacOS/Godot   # o la ruta de tu sistema

dotnet build 3dworld.csproj
"$GODOT" --headless --path . --import   # solo la primera vez
"$GODOT" --path .
```

Windows (PowerShell):

```powershell
git clone https://github.com/wencesbc/3dworld.git
cd 3dworld
$GODOT = "C:\ruta\a\Godot_v4.7.2-stable_mono_win64.exe"

dotnet build 3dworld.csproj
& $GODOT --headless --path . --import   # solo la primera vez
& $GODOT --path .
```

Si la primera importación en modo `--headless` se cierra con un error, repítela: es un fallo de Godot al importar desde cero, la segunda vez termina bien.

El proyecto arranca en el preset Tierra. Para empezar con otro:

```bash
"$GODOT" --path . -- --preset=Marte
"$GODOT" --path . -- --seed=2684
```

En PowerShell, igual con `& $GODOT` en lugar de `"$GODOT"`. La semilla puede ser un número o cualquier texto.

## Controles

### Mapa

| Acción | Control |
|---|---|
| Mover el globo | arrastrar, `WASD` |
| Zoom | rueda, pellizco, `Z` / `X`, doble clic |
| Girar e inclinar | clic derecho o `Shift` + arrastrar, `Q` / `E` |
| Bajar al suelo | mantener clic izquierdo |
| Volver a la vista inicial | `H` |

### A pie

| Acción | Control |
|---|---|
| Mirar | arrastrar |
| Andar o nadar | `WASD` o flechas, `Shift` para ir rápido |
| Girar | `Q` / `E` |
| Subir y bajar; bucear | `X` / `Z` |
| Ir a otro punto | mantener clic izquierdo |
| Volver al mapa | `Esc` |

### Planeta, tiempo y vista

| Acción | Control |
|---|---|
| Planeta aleatorio / con vida | `R` / `J` |
| Tiempo más lento / rápido / pausa | `1` / `2` / `3` |
| Retroceder / avanzar la hora | `4` / `5` |
| Retroceder / avanzar la estación | `6` / `7` |
| Mediodía en el lugar actual | `Y` |
| Tipo de luz (automática, real, fija) | `U` |
| Forzar el clima | `8` |
| Bajar / subir el mar (`Shift` ×10) | `,` / `.` |
| Ocultar el agua | `B` |
| Mirar al norte | `N` |
| Miniglobo / mostrar u ocultar el panel | `M` / `I` |
| Cambiar de pestaña (Sistema, Planeta, Vida, Controles) | `Tab` |
| Copiar el código de vista | `P` |
| Atmósfera / nubes / plantas y rocas / animales | `T` / `O` / `K` / `9` |
| Visión: visible / infrarrojo térmico / ecos | `0` |
| Colores / relieve exagerado / retícula | `C` / `V` / `G` |
| Niveles de detalle / malla | `L` / `F` |

El panel de la derecha agrupa la información en pestañas: **Sistema** (estrella y órbita), **Planeta** (cuerpo, atmósfera y superficie), **Vida** (bioma del lugar y especies) y **Controles**. A la izquierda queda el estado en vivo: posición, vista, hora, clima y rendimiento.

## Código de vista (para informar de errores)

`P` (o el botón «Copiar vista») copia al portapapeles un código que guarda la semilla, el preset, el modo (mapa o a pie), la posición, el rumbo, la inclinación o la altura de los ojos, la hora, la estación, el nivel del mar, el clima forzado y las opciones de visualización. También lo escribe en la consola.

```text
3dw1,seed=1,preset=Tierra,mode=walk,lat=46.5000000,lon=8.0000000,head=200.00,pitch=8.00,...
```

Para volver a esa vista, pega el código en el campo **Semilla** y pulsa Intro, o arranca con:

```bash
"$GODOT" --path . -- --view=3dw1,seed=1,preset=Tierra,...
```

El código no lleva espacios ni caracteres especiales de la terminal, así que se puede pegar sin comillas. Incluye el tamaño de ventana y el sistema operativo solo como referencia: para reproducir el encuadre exacto, usa `--resolution ANCHOxALTO`.

## Cómo está hecho

| Carpeta | Contenido |
|---|---|
| `csharp/` | Altura, mallas, ríos, clima y colocación de plantas (en hilos) |
| `scripts/` | Física del planeta, quadtree sobre cubo-esfera, cámaras, vegetación, interfaz |
| `shaders/` | Superficie, atmósfera, nubes, agua, plantas y cielo |

Las posiciones se calculan en 64 bits y la cámara permanece en el origen, para evitar temblores a escala planetaria sin compilar Godot en doble precisión.

## Limitaciones conocidas

- Los bosques densos son la vista más pesada (`K` oculta las plantas).
- Vistos desde muy lejos (unos 40 km) los ríos aún tienen el borde dentado, y no hay erosión real.
- Las montañas no proyectan sombra; la sombra de árboles y rocas es aproximada.
- Los animales no interactúan entre sí (los cazadores no cazan) y no hay fauna acuática.
- No hay sistemas con varias estrellas.

## Licencia

[PolyForm Noncommercial 1.0.0 con un término adicional de atribución](LICENSE.md). Puedes usar, modificar y distribuir el código para fines no comerciales. El uso comercial requiere permiso del autor.

Crédito obligatorio:

> 3dworld by Wenceslao Bernardez (ValaV) - https://github.com/wencesbc/3dworld

- **Si distribuyes el programa o una obra basada en él:** debe mostrar el crédito en pantalla, incluir la licencia y la línea `Required Notice` de [LICENSE.md](LICENSE.md), e indicar si lo has modificado.
- **Si publicas contenido generado** (imágenes, vídeos, directos, mapas o datos exportados): el crédito debe aparecer en el propio contenido o junto a él, por ejemplo en la descripción.

Este resumen no sustituye al texto de la licencia. Al restringir el uso comercial, el código es de fuente disponible, pero no «open source» según la definición de la OSI.

Proyecto desarrollado con ayuda de Claude Code.
