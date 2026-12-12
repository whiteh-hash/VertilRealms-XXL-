extends Node
## Script prohibido: usa OS.execute (lista negra §5).

func correr() -> void:
	var salida = OS.execute("ls", ["-la"])
	print(salida)
