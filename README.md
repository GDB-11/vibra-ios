# Vibra iOS

App nativa de streaming de música (SwiftUI, Swift 6) para un curso de iOS. *Todo el catálogo, o solo lo que amas.*

## Estado actual

Están las pantallas del diseño (estilo Aeroglass sobre Liquid Glass). El registro, el inicio de sesión, la cuenta, los estantes de Inicio y la reproducción usan el backend. Buscar también (VIBR2-1195). Biblioteca (listas, me gusta e historial) usa el backend (VIBR2-1215); compila, pero falta comprobarlo en el simulador. El muro de pago, las hojas de compra y la cuenta están conectados a StoreKit y al backend ([detalle](#compras-y-suscripción-en-pantalla)); este cambio se escribió sin poder compilarlo y está pendiente de comprobar en Xcode (VIBR2-1130).

El historial lo envía `PlaybackService` al terminar una canción, al cambiar a otra o al detenerla: cuenta los segundos escuchados, no la posición. Las vistas previas no se registran, y se pierde lo que suene al cerrar la app o la sesión. Las listas se crean desde «Añadir a una lista» en el menú de una canción; desde la pantalla de una lista se pueden renombrar, borrar, reordenar sus canciones y quitarlas.

El reproductor (`PlaybackService`) tiene audio en segundo plano. Todavía no hay cola, así que saltar de canción no hace nada. Si el audio falla a mitad de una pista, se avisa y al pulsar reproducir se pide otra URL y se empieza desde el principio.

## Probar la reproducción

El backend decide el acceso. Sin suscripción ni compra, tocar una pista abre la hoja de bloqueo y, si la pista la tiene, ofrece la vista previa de 30 s. Para oír pistas completas mientras no haya compras con StoreKit, la cuenta necesita un derecho creado con `POST /v1/storekit/transactions` (ver el README de `vibra-backend`; requiere el modo demo). No registres ni compartas tokens ni URL firmadas.

## Requisitos

- Xcode 26.6 (build 17F113).
- Objetivo mínimo: iOS 26.5, el SDK más reciente de ese Xcode (confirmado el 2026-11-24).
- La app se ejecuta solo en el simulador.

## Estructura

| Ruta | Contenido |
|---|---|
| `Vibra/` | Objetivo delgado: composición (`AppEnvironment`), navegación (`Navigation/`) y Live Activity |
| `Vibra/Intents/` | App Intents: atajos, `TrackEntity` e índice de Spotlight |
| `VibraWidgets/` | Extensión con el widget "Reproduciendo ahora" y la Live Activity |
| `Config/` | `Info.plist` parciales de la app (modo de fondo de audio) y de la extensión |
| `Packages/Domain` | Modelos, protocolos de repositorio y datos de ejemplo (`Samples/`), sin dependencias |
| `Packages/Networking` | Cliente de API y copia sincronizada del contrato |
| `Packages/Persistence` | Caché y metadatos de descargas |
| `Packages/Playback` | `PlaybackService`: `AVPlayer`, sesión de audio, Now Playing y comandos remotos |
| `Packages/Store` | StoreKit 2 y derechos |
| `Packages/DesignSystem` | Colores y componentes Aeroglass |
| `Packages/Features` | Un objetivo `<Nombre>Feature` por funcionalidad |
| `Packages/WidgetShared` | Tipos compartidos entre la app y la extensión |
| `Vibra.storekit` | Productos de prueba de StoreKit ([detalle](#productos-de-storekit)) |

## Pantallas

| Pantalla | Cómo llegar |
|---|---|
| Portada y acceso | Al abrir la app; "Comenzar" y después "Entrar" o "Crear cuenta" (necesita el backend). Con una sesión guardada se entra directamente |
| Inicio, Buscar, Biblioteca, Cuenta | Barra de pestañas. Inicio muestra los estantes «Novedades», «Artistas destacados» y «Tus compras» del backend, cada uno con «Ver todo» (VIBR2-1186); necesita el contrato v0.13.0 |
| Artista y álbum | Se abren desde los estantes de Inicio, desde «Ver todo» y desde los resultados de Buscar |
| Lista de reproducción | Biblioteca → Listas |
| Añadir a una lista | Menú «…» de una canción en cualquier lista de canciones |
| Reproductor y minirreproductor | Tocar una canción |
| Contenido bloqueado | Tocar una canción sin tener derecho a ella |
| Compra de álbum | Desde la pantalla de álbum (sin acceso por ahora) |
| Muro de pago | Insignia "Gratis", Cuenta → Suscripción o "Suscribirse" en la hoja de contenido bloqueado |

## Integrar el backend

1. Sincroniza el contrato (ver [Contrato de la API](#contrato-de-la-api)); el cliente se genera en `Networking` al compilar.
2. Implementa allí los protocolos pendientes de `Packages/Domain/Sources/Domain/Repositories`.
3. Sustituye los `Sample*` en `Vibra/AppEnvironment.swift`. Los repositorios remotos comparten una sola `APIConnection`.
4. Revisa los comentarios "Falta mostrar el error" en los ViewModels.

`isLocked` representa la respuesta del backend; la app no calcula derechos. La lista de pistas no lo trae, así que de momento no muestra candados. Los modelos de `Domain` se definieron a partir de `vibra-docs`, antes de que se publicaran los endpoints; contrástalos con el contrato al integrar cada uno.

## Productos de StoreKit

`Vibra.storekit` ya está asociado a la acción Run del esquema `Vibra`. Los identificadores y precios copian las semillas de `vibra-db` (`0001`, `0002`, `0004`, `0005`, `0006`, `0009`, `0010` y `0011`); si cambian allí, cámbialos aquí. **Cada álbum nuevo que se siembre necesita también sus productos aquí** (el álbum y cada pista) y en `StoreProductCheck`; si no, al comprarlo sale "Este producto no está disponible en la tienda ahora mismo". La tienda es Perú (PEN).

| Producto | Tipo | Precio |
|---|---|---|
| `vibra.plan.monthly` | Suscripción mensual, grupo "Vibra Premium" | S/ 16.90 |
| `vibra.plan.annual` | Suscripción anual, mismo grupo y nivel | S/ 149.90 |
| `vibra.album.the_new_abnormal` | No consumible | S/ 24.90 |
| `vibra.track.the_new_abnormal.01` a `.09` | No consumibles | S/ 3.40 |
| `vibra.album.a_whiter_shade_of_pale` | No consumible | S/ 24.90 |
| `vibra.track.a_whiter_shade_of_pale.1_01` | No consumible | S/ 3.40 |
| `vibra.album.magical_mystery_tour` | No consumible | S/ 24.90 |
| `vibra.track.magical_mystery_tour.1_01` a `.1_11` | No consumibles | S/ 3.40 |
| `vibra.album.is_this_it` | No consumible | S/ 24.90 |
| `vibra.track.is_this_it.1_01` a `.1_11` | No consumibles | S/ 3.40 |
| `vibra.album.dancing_undercover` | No consumible | S/ 24.90 |
| `vibra.track.dancing_undercover.1_01` a `.1_10` | No consumibles | S/ 3.40 |
| `vibra.album.room_on_fire` | No consumible | S/ 24.90 |
| `vibra.track.room_on_fire.1_01` a `.1_11` | No consumibles | S/ 3.40 |
| `vibra.album.tranquility_base_hotel_casino` | No consumible | S/ 24.90 |
| `vibra.track.tranquility_base_hotel_casino.1_01` a `.1_11` | No consumibles | S/ 3.40 |

**Comprobar la carga:** en las compilaciones Debug, la app pide los productos al arrancar. Ejecútala desde Xcode (⌘R) y filtra la consola por la categoría `StoreKit`: debe aparecer `Productos cargados: 73/73`. El archivo se aplica al lanzar la app desde Xcode; no se espera que cargue productos una `.app` instalada por otro medio, como en Run.cloud.

**Renovación acelerada para la demostración:** ya está guardada en `Vibra.storekit`. Para revisarla o volver a activarla, selecciona el archivo en Xcode y, en **Configuration Settings > Purchase Options > Subscription Renewal Rate**, elige **Any Renewal Every 30 Seconds**.

## Servicio de StoreKit

`PurchaseService` (`Packages/Store`) carga productos, compra, escucha `Transaction.updates` desde el arranque, restaura y registra cada transacción verificada con `POST /v1/storekit/transactions`. Los derechos y los rechazos se publican en `events()`.

| Respuesta del backend | Qué hace la app |
|---|---|
| 200 | Finaliza la transacción |
| 409 `duplicate-purchase` | Finaliza y vuelve a leer los derechos |
| 403 `demo-mode-disabled`, 5xx, 429 o sin red | No finaliza; reintenta (de 5 s a 5 min, y al volver a primer plano) |
| 400, 404 `product-not-found`, 422 `idempotency-key-reused` | No finaliza; avisa y registra. Reintenta al abrir la app de nuevo y al restaurar, con la misma clave |

- **Clave de idempotencia:** aleatoria, una por cuenta y transacción, guardada en `Application Support` antes de enviar. Cambia si cambia cualquier dato de la transacción.
- **Cuentas:** la compra lleva el código de la cuenta (`appAccountToken`) y solo se envía con esa sesión. Las creadas desde Xcode no lo llevan y van a la cuenta activa.
- **Cancelación:** si la renovación automática está desactivada, el periodo sigue en curso y el backend tiene la suscripción activa sin cancelar, se llama a `DELETE /v1/subscriptions/current`.
- **Reembolsos:** no se manejan. Una transacción revocada se finaliza sin enviarla.

**Prueba manual:** requiere `Billing:DemoMode=true` en el backend y una cuenta de prueba, porque escribe datos reales. Ejecuta desde Xcode, inicia sesión y abre **Debug > StoreKit > Manage Transactions**: crea una compra, crea una suscripción y desactiva su renovación. En la consola, filtra por la categoría `StoreKit`.

## Compras y suscripción en pantalla

`StoreBillingRepository` (`Packages/Store`) implementa `BillingRepository` con `PurchaseService` (compra y restauración), `GET /v1/plans` y `GET /v1/me/purchases` (`RemoteBillingCatalogRepository`, en `Networking`), y `GET /v1/me/entitlements` y `DELETE /v1/subscriptions/current`. `EntitlementsStore` guarda los derechos de la sesión, los relee al iniciar sesión y tras comprar, restaurar o cancelar, y escucha los eventos de `PurchaseService`; las funcionalidades lo ven como `EntitlementsProviding` (en `Domain`), porque no pueden importar `Store`.

- **Candados:** una pista o un álbum que el backend marca como bloqueado se abre si los derechos del usuario lo cubren. El catálogo real todavía marca todo como no bloqueado, así que el `403` de la reproducción sigue abriendo la hoja de bloqueo.
- **Compra cancelada, pendiente de aprobación o sin registrar:** aviso informativo en la hoja; la hoja sigue abierta.
- **Doble compra:** se detecta antes de abrir la tienda con los derechos y, si el backend responde `409 duplicate-purchase`, se avisa con "Ya tienes este contenido".
- **Cuenta:** estado de la suscripción (activa, cancelada con acceso hasta una fecha, pago pendiente, caducada), botón "Cancelar suscripción" y lista paginada de compras (tipo, fecha y precio: el catálogo real aún no resuelve títulos).

## Widget y Live Activity

- **Widget:** ejecuta la app y, en la pantalla de inicio del simulador, añade el widget mediano de Vibra. Muestra la canción que suena (título, artista y si está en pausa) y, sin canción, un estado vacío.
- **Live Activity:** abre una canción y bloquea el simulador (⌘L). También aparece en la Dynamic Island si el simulador la tiene. Se cierra al cerrar sesión.
- Al terminar una canción (todavía no hay cola), el widget vuelve al estado vacío y la Live Activity se cierra; el minirreproductor la conserva para volver a empezar.
- Tocar cualquiera de las dos abre el reproductor, siempre que haya sesión y una canción abierta.
- **Reproducir y pausar** son botones en el widget, en la pantalla de bloqueo y en la Dynamic Island expandida. Ejecutan `SetPlaybackIntent` (`VibraShared/`, compilado en la app y en la extensión) en el proceso de la app, sin abrirla, sobre el mismo `PlaybackService`. Anterior y siguiente se ven atenuados hasta que exista la cola.
- Al cerrar la app desde el selector de apps, `AppDelegate` vacía el widget y cierra la Live Activity. iOS solo avisa si el proceso sigue en ejecución (sonando, o recién pausado); si ya estaba suspendido, el primer toque en el botón es el que los limpia. No se recupera la última canción.
- **Sin verificar:** la compilación y la ejecución de estos botones (VIBR2-1266), incluido si les afecta el fallo de App Intents del Simulador de iOS 26.5 descrito más abajo.
- **App Group** `group.vibra.Vibra` (entitlements en `Vibra/Vibra.entitlements` y `VibraWidgets/VibraWidgets.entitlements`): la app guarda lo que suena con `NowPlayingStore` (`WidgetShared`) y recarga el widget con `WidgetCenter` solo cuando cambia la pista o el estado, para respetar el presupuesto de actualizaciones. Por eso el widget no tiene barra de avance.
- **Portada:** la app descarga la portada del álbum que suena, la reduce a miniatura y la guarda en el App Group (`ArtworkStore`), porque las extensiones no pueden descargar imágenes. Mientras no está, el widget y la Live Activity muestran la portada provisional.

## Atajos, Siri y Spotlight

Compila y las pruebas automatizadas pasan, pero falta verificarlo en ejecución (VIBR2-1163).

- **Atajos:** "Reproducir", "Pausar" y "Reproducir canción" aparecen en la app Atajos sin configurar nada. Las frases de Siri en español están en `Vibra/Intents/VibraShortcuts.swift`; las frases en inglés, en `Vibra/AppShortcuts.xcstrings`, y las respuestas en inglés, en `Vibra/Localizable.xcstrings`. Los textos de la app siguen en español.
- **Sin abrir la app:** los tres usan el mismo `PlaybackService`. "Reproducir" reanuda la canción abierta; si la app acaba de arrancar no hay ninguna y el atajo lo dice.
- **Acceso:** decide el backend (decisión 009). Sin derecho, "Reproducir canción" pone la vista previa de 30 s y lo avisa; sin vista previa, solo avisa. No abre el muro de pago.
- **Spotlight:** las canciones se indexan al iniciar sesión y se borran al cerrarla. Al tocar una se abre la app y se reproduce.
- **Limitación del simulador (2026-12-12, iOS 26.5):** los atajos aparecen en la app Atajos, pero al ejecutarlos sale "Unable to run App Shortcut" y la consola muestra `Attempted to fetch Auto Shortcuts, but couldn't find the AppShortcutsProvider`. Otro desarrollador [informa lo mismo](https://developer.apple.com/forums/thread/836585) con el proyecto de ejemplo de Apple.
- **Spotlight en el mismo simulador:** el indexado falla con `CSIndexErrorDomain -1000` (índice no disponible), así que las canciones no aparecen.
- **Sin verificar:** la ejecución de los atajos, la búsqueda en Spotlight, Siri, el arranque en segundo plano y la Live Activity creada desde un atajo. Las pruebas automatizadas sí pasan.

## Backend

Las compilaciones Debug y Release usan el backend desplegado en `https://vibra-api.rxlink.xyz` (ajuste de compilación `VIBRA_API_BASE_URL`). Para usar uno local, cambia el valor de Debug a `http://localhost:5080` y ejecuta `vibra-backend` en el mismo Mac (ver su README).

## Compilar y ejecutar

La primera vez, Xcode pide confiar en el complemento `OpenAPIGenerator`. En la línea de comandos, añade `-skipPackagePluginValidation`.

```bash
xcrun simctl list devices available
xcodebuild -scheme Vibra -destination 'platform=iOS Simulator,name=<simulador>' build
```

En Xcode, abre `Vibra.xcodeproj`, elige un simulador y pulsa ⌘R.

Para usar el simulador desde Linux, en el navegador, ver [Probar Vibra en el simulador de Run.cloud](docs/run-cloud.md).

## Pruebas

`FeaturesTests` cubre los ViewModels con los datos de ejemplo y dobles de prueba. Los paquetes son solo para iOS, así que `swift test` en macOS no sirve:

```bash
cd Packages/Features
xcodebuild -scheme Features -destination 'platform=iOS Simulator,name=<simulador>' test
```

`PlaybackTests` cubre `PlaybackService` con dobles de prueba, sin red ni audio:

```bash
cd Packages/Playback
xcodebuild -scheme Playback -destination 'platform=iOS Simulator,name=<simulador>' test
```

`NetworkingTests` cubre la renovación de tokens, el middleware, la lista de pistas, la búsqueda, la biblioteca, la reproducción, las transacciones de StoreKit y las fechas, sin red ni llavero:

```bash
cd Packages/Networking
xcodebuild -scheme Networking -destination 'platform=iOS Simulator,name=<simulador>' -skipPackagePluginValidation test
```

`StoreTests` cubre el servicio de compras con dobles y revisa `Vibra.storekit`. `StoreKitSessionTests` (la tienda local con `SKTestSession`) está **desactivada**: falla en el paquete porque no hay app anfitriona (`SKInternalErrorDomain Code=3`, `.notEntitled`). Las pruebas con StoreKit real se hacen a mano desde Xcode (Debug > StoreKit > Manage Transactions). Para reactivarlas, quita `.disabled` del `@Suite` cuando existan en un destino de pruebas con anfitrión:

```bash
cd Packages/Store
xcodebuild -scheme Store -destination 'platform=iOS Simulator,name=<simulador>' test
```

## Contrato de la API

```bash
./scripts/sync-contract.sh   # requiere vibra-contracts junto a este repositorio
```

La copia actual corresponde a la entrada v0.14.0 del `CHANGELOG.md` de `vibra-contracts`. Antes de sincronizar, revisa ese registro: una respuesta nueva obliga a actualizar los `switch` sobre el cliente generado.

De sus operaciones, la app usa `register`, `login`, `refreshSession`, `getCurrentUser`, `listTracks`, `search`, `getTrackStream` (con el `403` y su `previewUrl`), `registerStoreKitTransaction`, `getEntitlements`, `cancelSubscription`, las de artistas, álbumes, planes y compras, y las de listas, me gusta e historial.

`register`, `login` y `refreshSession` pueden responder `429` al superar el límite de solicitudes: la app pide esperar y conserva la sesión.
