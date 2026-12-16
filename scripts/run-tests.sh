#!/usr/bin/env bash
# Compila y prueba cada paquete y la app, y deja los resultados en test-logs/ para poder compartirlos.
# Los paquetes son solo para iOS: se prueban con xcodebuild en el simulador, no con `swift test`.
#
# Uso:   ./scripts/run-tests.sh [Paquete ...]     (sin argumentos: todos, y la app)
# Variable opcional: VIBRA_SIMULATOR_ID (por defecto, el iPhone 17 Pro del equipo).
# Salida: test-logs/<fecha>/{resumen.txt, errores.txt, <Paquete>.log, App.log}
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
simulator="${VIBRA_SIMULATOR_ID:-0B1E5D8C-2291-4DC4-85E3-472CF2A71BE1}"
destination="platform=iOS Simulator,id=$simulator"
out="$root/test-logs/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"

packages=("$@")
run_app=false
if [[ ${#packages[@]} -eq 0 ]]; then
  packages=(Domain Networking Persistence Store Features Playback)
  run_app=true
fi

summary="$out/resumen.txt"
{
  echo "Fecha: $(date)"
  echo "Destino: $destination"
  xcodebuild -version 2>&1 | head -2
  git -C "$root" rev-parse --abbrev-ref HEAD 2>/dev/null
  git -C "$root" rev-parse --short HEAD 2>/dev/null
  echo
} > "$summary"

failed=0
record() { # nombre código
  if [[ "$2" -eq 0 ]]; then echo "OK      $1" | tee -a "$summary"
  else echo "FALLÓ   $1 (código $2)" | tee -a "$summary"; failed=1; fi
}

for package in "${packages[@]}"; do
  # Un paquete sin pruebas (p. ej. Domain) no tiene acción de prueba: solo se compila.
  action=test
  [[ -d "$root/Packages/$package/Tests" ]] || action=build
  echo "== $package ($action) =="
  (cd "$root/Packages/$package" && xcodebuild \
    -scheme "$package" -destination "$destination" \
    -skipPackagePluginValidation -skipMacroValidation "$action") > "$out/$package.log" 2>&1
  record "$package ($action)" $?
done

if [[ "$run_app" == true ]]; then
  # El esquema Vibra no tiene acción de prueba: solo se compila.
  echo "== App (build) =="
  (cd "$root" && xcodebuild \
    -scheme Vibra -destination "$destination" \
    -skipPackagePluginValidation -skipMacroValidation build) > "$out/App.log" 2>&1
  record "App (build)" $?
fi

# Solo lo importante, para no tener que enviar los registros completos.
{
  for log in "$out"/*.log; do
    echo "##### $(basename "$log")"
    grep -E "error:|warning: .*(Sendable|actor|isolat|concurrency)|Test Case .* failed|Test .* failed|Issue recorded|✘|\*\* (TEST|BUILD) (FAILED|SUCCEEDED)|Executed [0-9]+ test|Test run with" "$log" | sort -u | head -150
    echo
  done
} > "$out/errores.txt"

echo
echo "Resultados en: ${out#"$root"/}"
echo "Envíame: resumen.txt y errores.txt (y el .log del paquete que falle, si hace falta)."
exit "$failed"
