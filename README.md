# btmicguard

Evita que macOS use el micrófono de tus audífonos Bluetooth como entrada predeterminada, para que no bajen a calidad de llamada cuando una app graba. Devuelve la entrada al micrófono del Mac y no toca la salida.

**Estado: experimental.** Funcionó en el único equipo probado, un MacBook Pro con macOS 26.6.2 y unos WF-1000XM6. Faltan reuniones reales, el reposo y otros equipos: ver [Qué está comprobado](#qué-está-comprobado).

## Por qué ocurre

En Bluetooth clásico, los audífonos tienen dos modos: uno para escuchar en alta calidad, sin micrófono, y otro para hablar y escuchar a la vez, en mono y con menos calidad. Cuando una app abre el micrófono de los audífonos, se activa el segundo modo hasta que la app lo suelta ([Apple](https://support.apple.com/en-us/102217), [Microsoft](https://techcommunity.microsoft.com/blog/windowsosplatform/cutting-the-wire-without-cutting-the-audio-quality/4447942)).

Con Bluetooth clásico no se pueden tener las dos cosas a la vez. Con unos WF-1000XM6, el registro de macOS 26.6.2 solo ofrece en modo llamada los códecs CVSD y mSBC, sin estéreo. Lo que sí se puede es que la app use otro micrófono, y eso es lo que automatiza esta herramienta.

Elegir el micrófono del Mac una vez en Ajustes no basta. En el equipo probado, macOS pasó la entrada a los audífonos en las tres conexiones observadas, aunque la entrada preferida era la del Mac. Por eso la herramienta vigila los cambios en vez de aplicar el ajuste una sola vez.

**El costo:** te escucharán por el micrófono del Mac. Si estás lejos del Mac o en un lugar ruidoso, puede convenirte más el de los audífonos: usa `pause`.

## Uso

Necesitas las Command Line Tools de Xcode. No hay otras dependencias.

```sh
make                        # compila build/btmicguard
./build/btmicguard status   # solo lectura: no cambia nada
./build/btmicguard run      # vigila hasta que pulses Ctrl-C
```

| Comando | Qué hace |
|---|---|
| `status` | Muestra los dispositivos, qué app usa qué micrófono y qué haría la herramienta. |
| `once` | Aplica la regla una vez y termina. |
| `run` | Aplica la regla ahora y cada vez que cambian los dispositivos de audio. |
| `pause` / `resume` | Deja de actuar / vuelve a actuar. También afecta a un `run` en marcha. |
| `restore` | Pausa y devuelve la entrada al micrófono Bluetooth que se había reemplazado. |

Opciones:

- `--dry-run`: solo informa, nunca cambia la entrada. Con `BTMICGUARD_DRY_RUN=1` en el entorno se aplica a todos los comandos.
- `--prefer "Nombre"`: usa ese micrófono en vez del integrado, buscándolo por parte del nombre. Repite la opción para dar un orden de preferencia, y pásala también a `once` y `resume` si la usas con `run`.

## Qué cambia y cómo revertirlo

Lo único que modifica en el sistema es la entrada de audio predeterminada, la misma que eliges en Ajustes del Sistema > Sonido > Entrada. No abre ningún micrófono, no graba, no usa la red y no pide permisos.

| Para… | Haz esto |
|---|---|
| Detenerla | Ctrl-C. La entrada se queda en el micrófono del Mac. |
| Usar el micrófono de los audífonos por un rato | `pause` y elígelo en Ajustes, o directamente `restore`. Después, `resume`. |
| Quitar el arranque automático y todos sus archivos | `make uninstall` |
| Volver atrás a mano | Elige la entrada que quieras en Ajustes del Sistema > Sonido. |

Guarda dos archivos en `~/Library/Application Support/btmicguard/`: `paused`, si está en pausa, y `previous-input`, con el identificador del micrófono reemplazado. Ese identificador puede incluir la dirección Bluetooth de los audífonos y no sale del Mac.

## Arranque automático (opcional)

Nada se inicia solo a menos que lo pidas:

```sh
make install     # inicia la herramienta ahora y en cada inicio de sesión
make uninstall   # la detiene y borra el agente, el binario copiado, el registro y los dos archivos
```

macOS puede avisarte de que se agregó un elemento en segundo plano. El registro queda en `~/Library/Logs/btmicguard.log`. Para usar `--prefer`, edita `launchd.plist` antes de instalar. Para actualizar, ejecuta `make install` otra vez.

La copia instalada no depende del repositorio. Para pausarla, reanudarla o revertir sin él:

```sh
~/Library/Application\ Support/btmicguard/btmicguard pause    # o resume, restore, status
```

Y para quitarla sin él, lo mismo que hace `make uninstall`:

```sh
launchctl bootout gui/$(id -u)/local.btmicguard
rm -rf ~/Library/Application\ Support/btmicguard ~/Library/LaunchAgents/local.btmicguard.plist ~/Library/Logs/btmicguard.log
```

## Límites conocidos

- **Solo cubre apps que siguen la entrada predeterminada.** Si una app tiene los audífonos elegidos en su propio selector, abrirá su micrófono igual. `status` muestra qué app está usando cuál.
- **Una app que ya tenía abierto el micrófono puede seguir con el anterior.** Reinicia la grabación o la llamada. En Chrome hay [reportes](https://zenn.dev/portalkeyinc/articles/4892e6d57ace70) de que a veces ni eso basta; ahí conviene elegir el micrófono del Mac en la propia app.
- **Puede oírse un corte de 1 a 2 segundos.** Si los audífonos toman la entrada mientras suena música, una app abierta puede pedir el modo llamada antes de que la herramienta la recupere. En las pruebas lo hizo WhatsApp sin estar grabando. No ocurrió en las dos reconexiones reales.
- **También deshace tu elección** si escoges el micrófono Bluetooth a propósito. Usa `pause` antes.
- **Con la tapa cerrada no usa el micrófono integrado**, porque el hardware lo desconecta ([Apple](https://support.apple.com/guide/security/hardware-microphone-disconnect-secbbd20b00b/web)). Solo actúa si hay un micrófono de `--prefer` conectado. Al abrir la tapa, espera al siguiente cambio de audio para volver a evaluar.
- **Un Mac sin micrófono integrado**, como el Mac mini, necesita `--prefer`.
- **Si otro programa insiste en elegir los audífonos**, hace hasta 5 cambios en 10 segundos y luego espera 60, para no alternar sin fin.
- **LE Audio** permite mejor calidad en ambos sentidos, pero no encontré confirmación oficial de que macOS lo use con audífonos de otras marcas. En la guía del WF-1000XM6, Sony explica cómo activarlo [con Android](https://helpguide.sony.net/mdr/2985/v1/en/contents/F025_Connecting_with_an_Android_smartphone_using_LE_Audio.html), y esa página no menciona macOS.

### Por app

| App | Qué micrófono usa | Qué hacer |
|---|---|---|
| Granola | En "Auto", el de la app de reunión si está abierto; si no, el del sistema ([ayuda oficial](https://docs.granola.ai/help-center/troubleshooting/transcription-issues)). | Al grabar sin reunión, basta con esta herramienta. En una reunión, revisa que la app de la llamada no tenga los audífonos elegidos. También puedes fijar el micrófono del Mac en Granola, que es lo que recomienda su ayuda. |
| WhatsApp | El del sistema en las notas de voz (comprobado). | Basta con esta herramienta para las notas de voz. Falta probar las llamadas. |
| Skydive (OpenAI) | El del sistema (comprobado). | Basta con esta herramienta. En `status` aparece como `com.apple.replayd`, el servicio de macOS con el que captura. |
| Zoom, Meet, Teams | El que elijas en su selector. | Elige el del sistema o el del Mac. |

## Qué está comprobado

En un MacBook Pro (MacBookPro18,1) con macOS 26.6.2, Swift 6.3.3 y unos WF-1000XM6, el 23 de diciembre de 2026, en una sola sesión.

**El cambio real de entrada:**

- Al dar la entrada a los audífonos por programa, la recuperó las 9 veces, en 4 a 208 ms.
- Al desconectar y volver a conectar los audífonos, la recuperó las 2 veces, en 115 y 154 ms.
- `pause`, `resume` y `restore` hicieron lo que dicen, y la salida no cambió.
- `make install` la dejó activa, también al actualizar sobre una versión anterior, y se reinició sola cuando se cerró el proceso. `make uninstall` no dejó archivos ni procesos.

**La calidad al grabar con música sonando.** Cada app se probó unos segundos sin la herramienta y con ella:

| App | Sin la herramienta | Con la herramienta |
|---|---|---|
| WhatsApp (nota de voz) | Modo llamada; la música se alejó | Música igual |
| Skydive | Modo llamada; la música se alejó | Música igual |
| Granola (sin reunión) | Modo llamada unos 2 segundos; no se oyó mal | Música igual |

Con la herramienta, los audífonos no entraron en modo llamada durante esas grabaciones, según el registro de Bluetooth de macOS. Ese mismo registro sí lo marcó en las pruebas sin ella.

**Con `make test`,** que no cambia el audio real:

- Las reglas de decisión y el ciclo completo contra un sistema de audio simulado: toma de la entrada, recuperación, pausa, reversión y freno.
- La lectura de los dispositivos reales y la recepción de avisos de cambio.

Además, el binario no importa funciones de captura de audio ni de red, y macOS no registró solicitudes de permisos.

**Falta comprobar:**

- Reuniones y llamadas reales: Granola junto a Meet o Zoom, y llamadas de WhatsApp.
- Conectar los audífonos cuando una app ya está grabando.
- El reposo, la tapa cerrada de verdad y varios días de uso.
- Que arranque al iniciar sesión. Quedó instalada para eso, pero no se cerró la sesión para verlo.
- Otros Mac, otras versiones de macOS y otros audífonos.

### Prueba con tus audífonos

1. Conecta los audífonos, pon música y comprueba con `status` que la entrada predeterminada son ellos. Si no, elígelos en Ajustes del Sistema > Sonido > Entrada y cierra Ajustes: Apple advierte que tener abierta esa pantalla también afecta la calidad.
2. Graba una nota de voz. Deberías oír la caída de calidad, y `status` debería marcar `IN USE` junto a los audífonos. Detén la grabación.
3. Ejecuta `./build/btmicguard run` en otra terminal. Debe registrar `switched input` de inmediato.
4. Guarda los audífonos en su estuche hasta que se desconecten y vuelve a conectarlos. La entrada debe volver sola al micrófono del Mac.
5. Graba de nuevo. La música debe mantener su calidad, y `status` debe mostrar la app usando el micrófono del Mac.

## Alternativas

**Sin instalar nada:** elige el micrófono del Mac en Ajustes del Sistema > Sonido > Entrada cada vez que conectes los audífonos, o fíjalo en el selector de cada app que lo tenga. Apple no menciona ningún ajuste que impida que los audífonos vuelvan a tomar la entrada, y en la guía de Sony no encontré cómo desactivar su micrófono.

**Otras herramientas** con la misma idea. No las instalé ni las comparé en uso; los datos vienen de sus páginas:

- [MicKeeper](https://github.com/fratayaydn/mickeeper): ventana de ajustes, macOS 13 o posterior, Apple silicon, licencia MIT.
- [MicLock](https://wantbefree.github.io/MicLock/): barra de menús, macOS 13 o posterior, Apple silicon, licencia MIT.
- [airpodssoundqualityfixer](https://github.com/milgra/airpodssoundqualityfixer): barra de menús, Unlicense.
- [MicGuard](https://github.com/milan0x/MicGuard): barra de menús, macOS 13 o posterior, solo para uso personal.
- [Urusai](https://github.com/Mnpn/Urusai): su página no indica licencia.

Si prefieres una interfaz gráfica, empieza por una de ellas. Esta es una versión mínima de línea de comandos, de unas 400 líneas de Swift, pensada para leerse y modificarse con facilidad.

## Desarrollo

`Sources/Policy.swift` contiene las reglas, sin tocar CoreAudio. `Sources/Guard.swift` habla con CoreAudio y `Sources/main.swift` es la línea de comandos. `make test` nunca cambia tu audio: bloquea la única función que escribe en el sistema y simula lo demás.
