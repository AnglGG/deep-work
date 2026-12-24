#!/bin/zsh
# El trabajo pesado (compilar, pruebas, simulador) de todos los checkouts en este Mac de 16 GB, por turnos: el primer carril es solo del
# simulador (`TURNO_IPHONE=1` si el guion no lo dice), y los otros cuatro (tres, con un simulador en marcha), de lo demás: uno siempre, y
# más solo si sobra memoria y procesador. Lo que mide va a solas (`TURNO_SOLO=1`, o si usa bench.py).
# Con batería y la tapa cerrada no entra nadie y lo que corre se queda parado hasta que se enchufe o se abra. Con batería y abierto, de uno en
# uno, sin simulador y por encima del 40 %. El tiempo parado o dormido no cuenta.
# A los 25 minutos se para solo (código 124), con todo lo que haya lanzado, y pasa el siguiente. Esperar no cuenta.
# Quien mide deja pasar a los demás 10 minutos; después cierra el paso hasta que el Mac se queda solo.
# El simulador no lo apagues tú: se queda encendido 10 minutos para el siguiente, y si no viene nadie, se apaga solo.
# Entre los del simulador pasan antes los que nombran sus recorridos (`-only-testing`), hasta que uno entero lleva 20 minutos esperando.
# Hay un segundo simulador, «Turno 17e B», para los guiones que usan el que les da el turno (`TURNO_SIMULADOR`), como los recorridos y las películas:
# entra si el Mac está enchufado, y queda memoria: un 40 % (45 con alguien delante) para arrancarlo, un 35 si ya está encendido. El que lleva escrito
# «Turno 17e», un identificador o `booted` va solo al primero.
# Uso: zsh scripts/turno.sh <orden> [argumentos…]
#      zsh scripts/turno.sh --resumen [horas]     en qué se fue el turno y cuánto esperó cada uno, sin esperar turno
exec python3 "${0:A:h}/turno.py" ${${1:#--resumen}:+1500} "$@"
