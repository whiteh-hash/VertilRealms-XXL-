extends Node
## Carga un script limpio: el análisis recursivo debe permitirlo.

const OTRO = preload("res://tests/data/valido.gd")

func usar() -> Node:
	return OTRO.new()
