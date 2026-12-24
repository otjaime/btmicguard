# btmicguard

Evita que macOS use el micrófono de tus audífonos Bluetooth como entrada predeterminada, para que no bajen a calidad de llamada cuando una app graba. Devuelve la entrada al micrófono que usabas antes, o al del Mac, y no toca la salida.

Se puede usar como [app en la barra de menús](#la-app) o desde la [línea de comandos](#la-línea-de-comandos).

<img src="docs/panel.png" width="384" alt="Panel de la app: dice «Protección activa» y tiene los controles «Proteger el sonido», «Micrófono», «Abrir al iniciar sesión» y «Salir».">

**Estado: experimental.** Funcionó en el único equipo probado, un MacBook Pro con macOS 26.6.2 y unos WF-1000XM6. Faltan reuniones reales, el reposo y otros equipos: ver [Qué está comprobado](#qué-está-comprobado).

## Por qué ocurre

En Bluetooth clásico, los audífonos tienen dos modos: uno para escuchar en alta calidad, sin micrófono, y otro para hablar y escuchar a la vez, en mono y con menos calidad. Cuando una app abre el micrófono de los audífonos, se activa el segundo modo hasta que la app lo suelta ([Apple](https://support.apple.com/en-us/102217), [Microsoft](https://techcommunity.microsoft.com/blog/windowsosplatform/cutting-the-wire-without-cutting-the-audio-quality/4447942)).

Con Bluetooth clásico no se pueden tener las dos cosas a la vez. Con unos WF-1000XM6, el registro de macOS 26.6.2 solo ofrece en modo llamada los códecs CVSD y mSBC, sin estéreo. Lo que sí se puede es que la app use otro micrófono, y eso es lo que automatiza esta herramienta.

Elegir el micrófono del Mac una vez en Configuración del Sistema no basta. En el equipo probado, macOS pasó la entrada a los audífonos en todas las reconexiones observadas, aunque la entrada preferida era la del Mac. Por eso la herramienta vigila los cambios en vez de aplicar el ajuste una sola vez.

**El costo:** te escucharán por el micrófono del Mac, o por el que usabas antes, y no por el de los audífonos. Si estás lejos del Mac o en un lugar ruidoso, puede convenirte más el de los audífonos: elígelo en la app o usa `pause`.

## La app

Necesitas un Mac con Apple silicon y macOS 13 o posterior.

1. Abre `BT-Mic-Guard-0.1.dmg` y arrastra **BT Mic Guard** a Aplicaciones. Si no tienes el archivo, `make dmg` lo crea en `build/`.
2. Ábrela. Si la descargaste, macOS la bloqueará la primera vez: ver [Si macOS la bloquea](#si-macos-la-bloquea).
3. Busca el ícono de audífonos en la barra de menús. La primera vez, su panel se abre solo.

| En el panel | Qué hace |
|---|---|
| Proteger el sonido | Pausa o reanuda la protección. |
| Micrófono | Cambia la entrada predeterminada. Si eliges el de tus audífonos, la protección se pausa para respetarlo. Si eliges otro, se reanuda y vuelve a ese cuando los audífonos tomen la entrada. |
| Abrir al iniciar sesión | Viene apagado. |
| Salir | Cierra la app, que deja de proteger. |

El ícono se atenúa en pausa. Cambia a una advertencia cuando una app usa el micrófono de los audífonos, y el panel dice cuál es.

Si no ves el ícono, abre la app otra vez desde Aplicaciones: el panel aparece aunque el ícono esté oculto. Si antes la usabas con `make install`, quítala con `make uninstall`, porque la app hace lo mismo.

### Si macOS la bloquea

La app no está firmada con una cuenta de desarrollador de Apple ni notarizada, así que macOS no puede verificarla. Los pasos son los de la [guía de Apple](https://support.apple.com/es-lamr/guide/mac-help/mh40616/mac), que advierte que saltarse este bloqueo es la forma más común en que un Mac se infecta con malware. Hazlo solo si confías en quien te la dio:

1. En el aviso, haz clic en **Listo**, no en **Mover al basurero**.
2. Abre Configuración del Sistema > Privacidad y seguridad y baja hasta Seguridad.
3. Haz clic en **Abrir de todos modos** y confirma con tu contraseña. El botón dura cerca de una hora después del intento.

Si la compilas en tu propio Mac, este bloqueo no aparece.

## La línea de comandos

Necesitas las Command Line Tools de Xcode, igual que para compilar la app. No hay otras dependencias.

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
- `--prefer "Nombre"`: usa ese micrófono antes que cualquier otro, buscándolo por parte del nombre. Repite la opción para dar un orden de preferencia, y pásala también a `once` y `resume` si la usas con `run`.

Cuando saca a los audífonos de la entrada, elige el primero que esté conectado: uno de `--prefer`, el último micrófono físico que usaste o el integrado. Por su cuenta no elige dispositivos virtuales, AirPlay ni el micrófono de un iPhone.

## Qué cambia y cómo revertirlo

Lo único que modifica en el sistema es la entrada de audio predeterminada, la misma que eliges en Configuración del Sistema > Sonido > Entrada. No abre ningún micrófono, no graba, no usa la red y no pide permisos.

| Para… | Haz esto |
|---|---|
| Detenerla | **Salir** en la app, o Ctrl-C en la terminal. La entrada se queda como está. |
| Usar el micrófono de los audífonos por un rato | Elígelo en el panel de la app. En la terminal, `restore`; después, `resume`. |
| Quitar la app | Apaga «Abrir al iniciar sesión», elige **Salir** y lleva la app al basurero. Borra también la carpeta de abajo. |
| Quitar lo que instaló `make install` | `make uninstall` |
| Volver atrás a mano | Elige la entrada que quieras en Configuración del Sistema > Sonido. |

Guarda hasta cuatro archivos en `~/Library/Application Support/btmicguard/`: `paused`, si está en pausa; `previous-input`, con el identificador del micrófono Bluetooth reemplazado; `last-mic`, con el del micrófono al que debe volver, y `welcomed`, si la app ya mostró su panel una vez. `previous-input` puede incluir la dirección Bluetooth de los audífonos. Nada de esto sale del Mac.

## Arranque automático sin la app (opcional)

Con la app, basta con «Abrir al iniciar sesión». Desde la línea de comandos:

```sh
make install     # inicia la herramienta ahora y en cada inicio de sesión
make uninstall   # la detiene y borra el agente, el binario copiado, el registro y los archivos de estado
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

- **Solo cubre apps que siguen la entrada predeterminada.** Si una app tiene los audífonos elegidos en su propio selector, abrirá su micrófono igual. El panel de la app y `status` muestran cuál es.
- **Una app que ya tenía abierto el micrófono puede seguir con el anterior.** Reinicia la grabación o la llamada. En Chrome hay [reportes](https://zenn.dev/portalkeyinc/articles/4892e6d57ace70) de que a veces ni eso basta; ahí conviene elegir el micrófono del Mac en la propia app.
- **Puede oírse un corte de 1 a 2 segundos.** Si los audífonos toman la entrada mientras suena música, una app abierta puede pedir el modo llamada antes de que la herramienta la recupere. En las pruebas lo hizo WhatsApp sin estar grabando. No ocurrió en las cuatro reconexiones reales que revisé.
- **También deshace tu elección** si escoges el micrófono Bluetooth en Configuración del Sistema. Elígelo en el panel de la app, o usa `pause` antes.
- **Con la tapa cerrada no usa el micrófono integrado**, porque el hardware lo desconecta ([Apple](https://support.apple.com/guide/security/hardware-microphone-disconnect-secbbd20b00b/web)). Solo actúa si hay otro al que volver: uno de `--prefer` o el último micrófono físico que usaste. Al abrir la tapa, espera al siguiente cambio de audio para volver a evaluar.
- **Un Mac sin micrófono integrado**, como el Mac mini, necesita `--prefer` o que hayas usado otro micrófono físico antes.
- **Si otro programa insiste en elegir los audífonos**, hace hasta 5 cambios en 10 segundos y luego espera 60, para no alternar sin fin.
- **No usa LE Audio**, porque macOS no lo ofrece. Ver [¿Y LE Audio?](#y-le-audio).

### Por app

| App | Qué micrófono usa | Qué hacer |
|---|---|---|
| Granola | En "Auto", el de la app de reunión si está abierto; si no, el del sistema ([ayuda oficial](https://docs.granola.ai/help-center/troubleshooting/transcription-issues)). | Al grabar sin reunión, basta con esta herramienta. En una reunión, revisa que la app de la llamada no tenga los audífonos elegidos. También puedes fijar el micrófono del Mac en Granola, que es lo que recomienda su ayuda. |
| WhatsApp | El del sistema en las notas de voz (comprobado). | Basta con esta herramienta para las notas de voz. Falta probar las llamadas. |
| Skydive (OpenAI) | El del sistema (comprobado). | Basta con esta herramienta. En `status` aparece como `com.apple.replayd`, el servicio de macOS con el que captura. |
| Zoom, Meet, Teams | El que elijas en su selector. | Elige el del sistema o el del Mac. |

## ¿Y LE Audio?

LE Audio es la versión nueva del audio Bluetooth, y permite escuchar en buena calidad mientras usas el micrófono. Sería la solución de fondo y los WF-1000XM6 la tienen, pero esta herramienta no puede activarla:

- **macOS la tiene apagada.** En el Mac probado, con macOS 26.6.2, el registro del sistema dice `LE Audio is disabled`, y los audífonos se conectan solo con los servicios clásicos.
- **Las apps no tienen cómo usarla.** Las API públicas de audio y Bluetooth del SDK 26.5 no mencionan LE Audio ni LC3, su códec. Tampoco encontré un ajuste documentado para encenderla.
- **macOS 27 no la anuncia.** Sus [notas de versión](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes) no mencionan Bluetooth ni LE Audio. No lo probé en esa versión.
- **El único intento que encontré tampoco pudo.** [auracast-macos](https://github.com/beachedazd/auracast-macos) explica que todavía no logra usar la radio del Mac y que necesita un controlador Bluetooth externo. Además, solo transmite: no recibe un micrófono.

Sony solo explica cómo usarla [con Android](https://helpguide.sony.net/mdr/2985/v1/en/contents/F025_Connecting_with_an_Android_smartphone_using_LE_Audio.html).

Para ver el estado en tu Mac:

```sh
/usr/bin/log show --last 1h --style compact --predicate 'process == "bluetoothd" AND eventMessage BEGINSWITH "LE Audio is"'
```

Si no muestra nada, prueba con `--last 1d`. Si algún día responde `enabled`, habrá que revisar la regla: hoy la herramienta trata todos los micrófonos Bluetooth como si bajaran la calidad.

Otra vía es un adaptador USB con LE Audio propio, como el [Creative BT-W6](https://us.creative.com/p/speakers/creative-bt-w6). No encontré pruebas de cómo suena el micrófono de estos audífonos con uno de ellos en un Mac.

## Qué está comprobado

En un MacBook Pro (MacBookPro18,1) con macOS 26.6.2, Swift 6.3.3 y unos WF-1000XM6, el 23 de diciembre de 2026, en una sola sesión.

**El cambio real de entrada,** con la línea de comandos. La app usa el mismo código de protección:

- Al dar la entrada a los audífonos por programa, la recuperó las 9 veces, en 4 a 208 ms.
- Al desconectar y volver a conectar los audífonos, la recuperó las 4 veces, en 115, 154, 226 y 326 ms. Las dos últimas fueron reconexiones normales, con la copia instalada.
- `pause`, `resume` y `restore` hicieron lo que dicen, y la salida no cambió.
- `make install` la dejó activa, también al actualizar sobre una versión anterior, y se reinició sola cuando se cerró el proceso. `make uninstall` no dejó archivos ni procesos.

**La calidad al grabar con música sonando.** Cada app se probó unos segundos sin la herramienta y con ella:

| App | Sin la herramienta | Con la herramienta |
|---|---|---|
| WhatsApp (nota de voz) | Modo llamada; la música se alejó | Música igual |
| Skydive | Modo llamada; la música se alejó | Música igual |
| Granola (sin reunión) | Modo llamada unos 2 segundos; no se oyó mal | Música igual |

Con la herramienta, los audífonos no entraron en modo llamada durante esas grabaciones, según el registro de Bluetooth de macOS. Ese mismo registro sí lo marcó en las pruebas sin ella.

**La app:**

- Instalada en Aplicaciones y con música sonando, se desconectaron y volvieron a conectar los audífonos. Recuperó la entrada en 135 ms, no hubo modo llamada y la música sonó igual.
- «Abrir al iniciar sesión» se encendió, se apagó y se volvió a encender, y macOS registró cada cambio.
- Con un sistema de audio simulado, pulsé los demás controles y cada uno hizo lo que dice. El panel se abrió solo la primera vez, y también con el ícono oculto.
- En 20 segundos en segundo plano no gastó CPU medible. Ocupa entre 12 y 26 MB, según si ya mostró su panel.
- El `.dmg` se monta, contiene la misma app que se compiló y su firma está íntegra. Simulé una descarga, y macOS la rechaza, como se explica [arriba](#si-macos-la-bloquea).

**Con `make test`,** que no cambia el audio real:

- Las reglas de decisión, los textos del panel y el ciclo completo contra un sistema de audio simulado: toma de la entrada, recuperación, vuelta al último micrófono, pausa, reversión y freno.
- La lectura de los dispositivos reales y la recepción de avisos de cambio.

Además, ninguno de los dos programas importa funciones de captura de audio ni de red, y macOS no registró solicitudes de permisos.

**Falta comprobar:**

- Que la app avise cuando otra usa el micrófono de los audífonos. Solo se probó con el audio simulado.
- Que la app se abra de verdad al iniciar sesión. Quedó registrada para eso, pero no se cerró la sesión para verlo.
- Que `make install` inicie la herramienta al iniciar sesión, por el mismo motivo.
- Abrir el `.dmg` descargado en otro Mac, y la app en macOS 13, 14 y 15.
- Usar el panel con VoiceOver.
- Reuniones y llamadas reales: Granola junto a Meet o Zoom, y llamadas de WhatsApp.
- Conectar los audífonos cuando una app ya está grabando.
- El reposo, la tapa cerrada de verdad y varios días de uso.
- Volver a un micrófono USB real. Se probó con el audio simulado, porque no había uno conectado.
- Que siga protegiendo después de un reinicio del servicio de audio. Vuelve a registrarse, como indica Apple, pero provocar ese reinicio pide la contraseña de administrador y corta todo el sonido.
- Otros Mac, otras versiones de macOS y otros audífonos.

### Prueba con tus audífonos

1. Conecta los audífonos, pon música y comprueba con `status` que la entrada predeterminada son ellos. Si no, elígelos en Configuración del Sistema > Sonido > Entrada y cierra esa ventana: Apple advierte que tener abierta esa pantalla también afecta la calidad.
2. Graba una nota de voz. Deberías oír la caída de calidad, y `status` debería marcar `IN USE` junto a los audífonos. Detén la grabación.
3. Ejecuta `./build/btmicguard run` en otra terminal. Debe registrar `switched input` de inmediato.
4. Guarda los audífonos en su estuche hasta que se desconecten y vuelve a conectarlos. La entrada debe volver sola al micrófono del Mac.
5. Graba de nuevo. La música debe mantener su calidad, y `status` debe mostrar la app usando el micrófono del Mac.

## Alternativas

**Sin instalar nada:** elige el micrófono del Mac en Configuración del Sistema > Sonido > Entrada cada vez que conectes los audífonos, o fíjalo en el selector de cada app que lo tenga. Apple no menciona ningún ajuste que impida que los audífonos vuelvan a tomar la entrada, y en la guía de Sony no encontré cómo desactivar su micrófono.

**Otras herramientas.** No las instalé. Los datos vienen de su código o de su documentación:

- [MicKeeper](https://github.com/fratayaydn/mickeeper) (MIT) y [MicLock](https://github.com/WantbeFree/MicLock) (Unlicense en su repositorio, MIT en su web) hacen lo mismo que esta, también con interfaz gráfica, y piden Apple silicon y macOS 13 o posterior. MicKeeper está firmada y notarizada: si no quieres saltarte el bloqueo de macOS, empieza por ella.
- [Blue Bloom](https://github.com/jonathanlu98/bluebloom) (MIT) va por otro camino: maneja los audífonos en lugar de macOS y ocupa su canal de manos libres. Según su documentación, así no pasan a modo llamada aunque una app los elija por su cuenta, y además puede transmitir en LDAC. A cambio, depende de interfaces privadas de macOS, instala un dispositivo de audio con contraseña de administrador y no deja usar el micrófono de los audífonos, salvo que actives esa opción. Menciona pruebas con los Sony WH-1000XM4 y XM5, no con los WF-1000XM6.
- [MicGuard](https://github.com/milan0x/MicGuard) se parece a las primeras y tiene más opciones, pero su licencia es solo para uso personal.
- [airpodssoundqualityfixer](https://github.com/milgra/airpodssoundqualityfixer) (Unlicense) y [Urusai](https://github.com/Mnpn/Urusai) (no indica licencia) aplican la misma idea. No tienen cambios desde 2024 y 2022.

De MicKeeper vienen dos ideas de esta herramienta: volver al último micrófono en uso y volver a escuchar cuando se reinicia el servicio de audio. El código es propio.

Esta es una versión mínima, de unas 800 líneas de Swift, pensada para leerse y modificarse con facilidad.

## Desarrollo

`Sources/Policy.swift` contiene las reglas, sin tocar CoreAudio. `Sources/Guard.swift` habla con CoreAudio y `Sources/main.swift` es la línea de comandos. La app está en `App/`: reutiliza los dos primeros y agrega el panel y el ícono. `make app` la compila para el tipo de Mac en que lo ejecutas, y `make dmg` crea el instalador. La versión está en `App/Info.plist`.

`make test` nunca cambia tu audio: bloquea la única función que escribe en el sistema y simula lo demás.

## Licencia

[MIT](LICENSE). Puedes usarlo, modificarlo y compartirlo si conservas el aviso de autoría. Se ofrece sin garantías.
