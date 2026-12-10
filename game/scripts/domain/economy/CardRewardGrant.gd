## Accorde ou réserve la première forme d’une lignée sur un inventaire candidat.
extends RefCounted


static func apply(inventory: PlayerInventory, raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {"ok": false, "reason": "Récompense de carte invalide."}
	var lineage := str(raw.get("lineage_id", ""))
	var family := PlayerInventory.affinity_of(lineage)
	if family == "":
		return {"ok": false, "reason": "Lignée de récompense inconnue."}
	if not inventory.has_section(family):
		inventory.pending_card_rewards[lineage] = true
		return {"ok": true, "reward": {"lineage_id": lineage, "deferred": true, "god_id": family}}
	inventory.discover(lineage)
	return {"ok": true, "reward": {"lineage_id": lineage}}
