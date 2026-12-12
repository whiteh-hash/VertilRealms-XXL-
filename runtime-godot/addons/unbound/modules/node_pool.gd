class_name UnboundNodePool
extends Node
## NodePool (Fase 3 Opt-In) — Pool reutilizable genérico de nodos Godot sin
## asignaciones repetidas ni supuestos de género.

signal node_acquired(node: Node)
signal node_released(node: Node)

var template_scene_path: String = ""
var node_class_name: String = "Node3D"
var max_capacity: int = 32
var _free_items: Array[Node] = []
var _active_items: Array[Node] = []


func configure(cfg: Dictionary) -> Dictionary:
	clear_pool()
	template_scene_path = String(cfg.get("scene_path", "")).strip_edges()
	node_class_name = String(cfg.get("node_class", "Node3D")).strip_edges()
	if node_class_name == "":
		node_class_name = "Node3D"
	max_capacity = clampi(int(cfg.get("max_capacity", 32)), 1, 512)
	var prewarm := clampi(int(cfg.get("prewarm", 8)), 0, max_capacity)

	if template_scene_path == "" and not ClassDB.class_exists(node_class_name):
		return { "ok": false, "error": "Clase de nodo inexistente: %s" % node_class_name }
	if template_scene_path != "" and not ResourceLoader.exists(template_scene_path):
		return { "ok": false, "error": "Escena plantilla inexistente: %s" % template_scene_path }

	for i in range(prewarm):
		var item := _instantiate_item(i)
		if item == null:
			return { "ok": false, "error": "No se pudo instanciar elemento de pool" }
		_deactivate(item)
		add_child(item)
		_free_items.append(item)

	return {
		"ok": true,
		"ruta": str(get_path()) if is_inside_tree() else name,
		"prewarmed": _free_items.size(),
		"max_capacity": max_capacity,
		"active_count": _active_items.size(),
		"free_count": _free_items.size(),
	}


func acquire() -> Node:
	var item: Node = null
	if not _free_items.is_empty():
		item = _free_items.pop_back()
	elif (_active_items.size() + _free_items.size()) < max_capacity:
		item = _instantiate_item(_active_items.size())
		if item != null:
			add_child(item)
	if item == null:
		return null
	_activate(item)
	_active_items.append(item)
	node_acquired.emit(item)
	return item


func release(item: Node) -> bool:
	if item == null:
		return false
	var idx := _active_items.find(item)
	if idx == -1:
		return false
	_active_items.remove_at(idx)
	_deactivate(item)
	_free_items.append(item)
	node_released.emit(item)
	return true


func get_stats() -> Dictionary:
	return {
		"active_count": _active_items.size(),
		"free_count": _free_items.size(),
		"total_count": _active_items.size() + _free_items.size(),
		"max_capacity": max_capacity,
	}


func clear_pool() -> void:
	for n in _active_items:
		if n != null and is_instance_valid(n):
			if n.get_parent() == self:
				remove_child(n)
			n.free()
	for n in _free_items:
		if n != null and is_instance_valid(n):
			if n.get_parent() == self:
				remove_child(n)
			n.free()
	_active_items.clear()
	_free_items.clear()


func _instantiate_item(idx: int) -> Node:
	if template_scene_path != "":
		var packed := load(template_scene_path) as PackedScene
		if packed == null:
			return null
		var inst := packed.instantiate()
		inst.name = "PoolItem_%d" % idx
		return inst
	if not ClassDB.can_instantiate(node_class_name):
		return null
	var obj := ClassDB.instantiate(node_class_name)
	var node := obj as Node
	if node == null:
		return null
	node.name = "PoolItem_%d" % idx
	return node


func _activate(item: Node) -> void:
	item.set_process(true)
	item.set_physics_process(true)
	if item is Node3D:
		(item as Node3D).visible = true
	elif item is CanvasItem:
		(item as CanvasItem).visible = true


func _deactivate(item: Node) -> void:
	item.set_process(false)
	item.set_physics_process(false)
	if item is Node3D:
		(item as Node3D).visible = false
	elif item is CanvasItem:
		(item as CanvasItem).visible = false
