extends Node
## Script prohibido: crea un Thread (el paralelismo decide el runtime).

func lanzar() -> void:
	var hilo = Thread.new()
	hilo.start(func(): pass)
