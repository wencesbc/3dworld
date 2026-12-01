class_name ViewCode
## Text that records a view (planet, place, camera, time and display options)
## so it can be shared and reproduced exactly.
##
## Format: "3dw1,key=value,key=value,..." with values URI-encoded. Readable and
## editable by hand, and safe to paste in a shell without quotes.

const PREFIX := "3dw1"


## `fields` is a list of [key, value] pairs, kept in order.
static func encode(fields: Array) -> String:
	var parts := [PREFIX]
	for field in fields:
		parts.append("%s=%s" % [field[0], str(field[1]).uri_encode()])
	return ",".join(parts)


## Empty if `text` is not a view code.
static func decode(text: String) -> Dictionary:
	text = text.strip_edges()
	if not text.begins_with(PREFIX + ","):
		return {}
	var fields := {}
	for part in text.trim_prefix(PREFIX + ",").split(",", false):
		var pair := part.split("=", true, 1)
		if pair.size() == 2:
			fields[pair[0]] = pair[1].uri_decode()
	return fields


static func is_code(text: String) -> bool:
	return text.strip_edges().begins_with(PREFIX + ",")


## Number with enough decimals to round-trip the view, without trailing noise.
static func number(value: float, decimals: int) -> String:
	return String.num(value, decimals)


static func flags(values: Dictionary) -> String:
	var text := ""
	for letter in values:
		if values[letter]:
			text += letter
	return text
