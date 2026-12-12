extends Node
## Carga un script que viola la lista negra: el análisis recursivo (§7.3)
## debe rechazar este script aunque su propio fuente sea limpio.

func indirecto() -> Node:
	var s = load("res://tests/data/malo_indirecto.gd")
	return s.new()
