## Répartition stable des quêtes uniques à partir de la projection de QuestService.
extends RefCounted


static func group(entries: Array) -> Dictionary:
	var sections := {"active": [], "finished": [], "secrets": []}
	for entry in entries:
		if entry["finished"]:
			sections["finished"].append(entry)
		elif entry.get("kind") == "secret" and entry["claimable"]:
			sections["secrets"].append(entry)
		else:
			sections["active"].append(entry)
	return sections
