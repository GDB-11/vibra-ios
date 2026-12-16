# Probar Vibra en el simulador de Run.cloud

Sirve para usar el simulador de iOS desde Linux, en el navegador. La app se compila en un Mac y el resto se hace con la CLI `runcloud`.

Probado el 2026-12-05 con `runcloud` 0.2.232. La CLI cambia: ante un error, consulta `runcloud <comando> --help`.

> **Cuidado**
> - El simulador gasta créditos (0,02 USD por minuto en la fecha de la prueba). Pon siempre `--hard-timeout` y borra la sesión al terminar.
> - El enlace de la sesión da acceso a ella: no lo compartas ni lo guardes en el repositorio.
> - Escribes tu contraseña en un simulador de terceros: usa una cuenta de prueba.
> - No compartas registros sin filtrar: pueden incluir URL firmadas.

## 1. Preparar la CLI

```bash
runcloud login      # solo la primera vez (no probado en esta guía)
runcloud whoami     # cuenta con sesión iniciada
runcloud credits    # saldo y tiempo estimado
```

## 2. Compilar en el Mac

Desde la raíz del repositorio:

```bash
rm -rf build/runcloud
xcodebuild -scheme Vibra -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/runcloud \
  -skipPackagePluginValidation ONLY_ACTIVE_ARCH=NO build
COPYFILE_DISABLE=1 tar -czf ~/Desktop/Vibra.tar.gz \
  -C build/runcloud/Build/Products/Debug-iphonesimulator Vibra.app
```

El paquete contiene `Vibra.app` en la raíz, para `x86_64` y `arm64`. Cópialo a `~/Downloads/` en Linux. Vuelve a compilar después de cada cambio en el código.

### Con compras simuladas (`DEMO_STORE`)

Run.cloud no carga `Vibra.storekit`. Para comprar y suscribirse ahí, compila con el flag `DEMO_STORE`. Solo existe en Debug: con Release la compilación falla a propósito.

```bash
rm -rf build/runcloud
xcodebuild -scheme Vibra -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/runcloud \
  -skipPackagePluginValidation ONLY_ACTIVE_ARCH=NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DEBUG DEMO_STORE' build
COPYFILE_DISABLE=1 tar -czf ~/Desktop/Vibra.tar.gz \
  -C build/runcloud/Build/Products/Debug-iphonesimulator Vibra.app
```

Sin el flag, la app usa StoreKit real. El código simulado está en `Vibra/Demo/` (`#if DEMO_STORE`) y en `Packages/Store/Sources/Store/Demo/` (`#if DEBUG`), así que Release no lo incluye.

## 3. Crear la sesión

```bash
runcloud ios create --platform-version 26.5 --device-name "iPhone 17e" \
  --display-name vibra-test \
  --install ~/Downloads/Vibra.tar.gz \
  --hard-timeout 5m --inactivity-timeout 5m
```

Abre en el navegador la `url` de la respuesta y anota el `id`. Si la app no está abierta, toca su icono.

- `--hard-timeout`: duración máxima. El tiempo corre desde que se crea la sesión.
- `--inactivity-timeout`: cierre por inactividad. Si es más corto que una pista, la sesión puede cerrarse mientras solo escuchas.
- Para oír una pista completa, el límite debe cubrir el inicio de sesión y la duración de la pista.

## 4. Durante la sesión

`<id>` es el de la sesión.

```bash
runcloud ios list                    # sesiones activas
runcloud ios get <id>                # estado de una sesión
runcloud ios launch-app <id> vibra.Vibra --terminate-running     # no probado
runcloud ios screenshot <id> --output ~/Downloads/vibra.png      # no probado
runcloud ios audio <id> --duration 10 --output ~/Downloads/vibra.wav   # no probado
```

`ios audio` graba la salida de sonido del simulador. Ante un fallo de audio ayuda a separar:

| Grabación | Lo que oyes | Dónde mirar primero |
|---|---|---|
| Limpia | Mal o nada | La transmisión de Run.cloud al navegador |
| Mal o en silencio | Mal o nada | El simulador, la app o la entrega del audio |

### Registros

Solo se pueden leer con la sesión activa. Este filtro quita URL y tokens antes de guardar; aun así, revisa el archivo antes de compartirlo. `--follow` no admite `--tail`.

```bash
runcloud ios logs <id> --follow \
  | sed -u -E 's#[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]"]+#<url>#g; s#(sig|token|exp)=[^&[:space:]"]+#\1=<redacted>#g; s#eyJ[A-Za-z0-9_.-]{20,}#<token>#g' \
  > /tmp/vibra-sim.log
```

## 5. Cerrar la sesión

```bash
runcloud ios delete <id>
runcloud ios list        # no debe quedar ninguna
```

## Qué probar

Para oír pistas completas la cuenta necesita un derecho (ver el README de `vibra-backend`, "Transacciones de StoreKit"; requiere el modo demo). Prueba antes el bloqueo, porque con el derecho activo ya no aparece.

1. Iniciar sesión: la lista de pistas carga.
2. Tocar una pista sin derecho: hoja de bloqueo y vista previa de 30 s.
3. Con el derecho: una pista completa, de principio a fin.
4. Ir a la pantalla de inicio y bloquear: audio en segundo plano y controles.

Las compras con StoreKit real no se pueden probar aquí: Run.cloud no carga `Vibra.storekit`.

### Compras simuladas

Con una compilación `DEMO_STORE` y una cuenta de prueba sin derechos. El periodo mensual dura 30 días y el anual 365; se renueva 15 s antes de acabar mientras la app está abierta. Para probar una renovación o el fin del periodo en una sesión, acorta antes `DemoStoreKitGateway.period(for:)`.

Antes de empezar, comprueba la conexión con el backend:

- la app inicia sesión (alcanza el backend);
- `Billing:DemoMode` está en `true` (si no, `POST /v1/storekit/transactions` responde `403 demo-mode-disabled`);
- la primera compra responde `200` (el backend acepta los identificadores `demo-…` y las fechas).

Después, contrasta cada paso con `GET /v1/me/entitlements`:

1. Iniciar una compra y cancelarla en el diálogo: no se registra nada.
2. Comprar una pista y un álbum: se pueden escuchar completos.
3. Contratar el plan mensual: `currentPeriodEnd` queda a 30 días.
4. Cuenta > Cancelar suscripción > confirmar: `cancelAtPeriodEnd` es `true`.
5. Al fin del periodo se retira el acceso (con 30 días no se ve en una sesión).
6. Volver a contratar.
7. Cerrar y abrir la app, y cerrar e iniciar sesión: se ve el mismo estado.

Al terminar, desactiva el modo demo en el servidor (decisión 010).

## Problemas conocidos

- **Audio:** hubo sesiones con problemas de sonido y otras sin ellos; la causa no se determinó. Prueba a recargar la página o a crear otra sesión.
- **Compilar desde Linux no funciona todavía.** `runcloud xcode build` falló en `Validate plug-in "OpenAPIGenerator"`: no se encontró cómo pasar `-skipPackagePluginValidation`.

### Compilación en Run.cloud (referencia)

Sube el código fuente y consume créditos. Desde la raíz del repositorio:

```bash
runcloud xcode build . --project Vibra.xcodeproj --scheme Vibra \
  --sdk iphonesimulator --configuration Debug \
  --ignore '(^|/)\.git(/|$)' --ignore 'PENDIENTE' \
  --timeout-seconds 900 --detach --json     # devuelve el id de la compilación

runcloud xcode wait <id-compilación>
runcloud xcode get <id-compilación> --json
runcloud xcode logs <id-compilación>
runcloud xcode cancel <id-compilación>      # no probado
```
