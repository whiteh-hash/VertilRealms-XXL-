extends Node
## Juego de cartas por fases (draw -> play -> end_turn) usando GameFlow y EventBus.

var deck: Array = ["strike_1", "shield_2", "focus_3", "spark_4", "draw_5"]
var hand: Array = []
var discard: Array = []
var energy := 3
var turn_number := 1
var cards_played := 0

func setup_match() -> void:
    hand.clear()
    discard.clear()
    energy = 3
    turn_number = 1
    cards_played = 0
    UnboundCore.flow.reset()
    UnboundCore.flow.register_state("draw")
    UnboundCore.flow.register_state("play")
    UnboundCore.flow.register_state("end_turn")
    UnboundCore.flow.set_strict_transitions(true)
    UnboundCore.flow.register_transition("draw", "play", "drawn")
    UnboundCore.flow.register_transition("play", "end_turn", "pass")
    UnboundCore.flow.register_transition("end_turn", "draw", "next_turn")
    UnboundCore.flow.go_to("draw")

func draw_cards(n: int) -> int:
    if UnboundCore.flow.get_current_state() != "draw":
        return 0
    var count := 0
    for _i in range(n):
        if deck.is_empty():
            break
        hand.append(deck.pop_front())
        count += 1
    UnboundCore.flow.trigger("drawn", { "count": count })
    return count

func play_card(index: int) -> bool:
    if UnboundCore.flow.get_current_state() != "play":
        return false
    if index < 0 or index >= hand.size() or energy <= 0:
        return false
    var card_id: String = String(hand[index])
    hand.remove_at(index)
    discard.append(card_id)
    energy -= 1
    cards_played += 1
    UnboundCore.events.emit_event("card_played", { "card": card_id, "energy_left": energy }, "cards")
    return true

func end_turn() -> void:
    if UnboundCore.flow.get_current_state() == "play":
        UnboundCore.flow.trigger("pass")
        turn_number += 1
        energy = 3
        UnboundCore.flow.trigger("next_turn")
