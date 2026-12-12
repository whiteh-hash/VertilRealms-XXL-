extends Node
## Script prohibido: crea un HTTPRequest (la red vive en Kotlin).

func pedir(url: String) -> void:
	var http = HTTPRequest.new()
	add_child(http)
	http.request(url)
