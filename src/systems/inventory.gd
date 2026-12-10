class_name Inventory
extends RefCounted
## A weight-limited list of item instances (see [Items]). Wraps an existing
## Array by reference so world containers, bags and the player share one
## implementation and save data stays a plain Array.
##
## Usage:
## [codeblock]
## var inv := Inventory.new(container["items"], 20.0)
## if inv.can_fit(item): inv.add(item)
## inv.take("nails", 4)
## [/codeblock]

var items: Array
var capacity: float
var label: String = ""


func _init(arr: Array = [], cap: float = 15.0) -> void:
	items = arr
	capacity = cap


func total_weight() -> float:
	var w := 0.0
	for it in items:
		w += Items.weight(it)
	return w


func free_weight() -> float:
	return capacity - total_weight()


func can_fit(it: Dictionary) -> bool:
	return total_weight() + Items.weight(it) <= capacity + 0.0001


## Adds an item, merging into existing stacks when possible. Does not check capacity.
func add(it: Dictionary) -> void:
	var remaining := int(it.get("n", 1))
	var mx := Items.stack_max(str(it["id"]))
	if mx > 1:
		for other in items:
			if remaining <= 0:
				break
			if Items.can_stack(other, it) and int(other["n"]) < mx:
				var move := mini(mx - int(other["n"]), remaining)
				other["n"] = int(other["n"]) + move
				if it.has("age"):
					other["age"] = maxf(float(other.get("age", 0.0)), float(it["age"]))
				remaining -= move
	while remaining > 0:
		var part := it.duplicate(true)
		part["n"] = mini(remaining, mx)
		remaining -= int(part["n"])
		items.append(part)


## Splits stacks larger than their item allows (bottles saved as stacks by
## older versions) into separate units.
func split_oversized() -> void:
	var out: Array = []
	for it in items:
		var mx := Items.stack_max(str(it["id"]))
		var n := int(it.get("n", 1))
		if n <= mx:
			out.append(it)
			continue
		while n > 0:
			var part: Dictionary = it.duplicate(true)
			part["n"] = mini(n, mx)
			n -= int(part["n"])
			out.append(part)
	items.clear()
	items.append_array(out)


## Splits every stack of containers into single units, so filling or
## emptying one does not change the others.
func split_containers() -> void:
	var out: Array = []
	for it in items:
		var n := int(it.get("n", 1))
		if n <= 1 or not it.has("fl"):
			out.append(it)
			continue
		for i in n:
			var one: Dictionary = it.duplicate(true)
			one["n"] = 1
			out.append(one)
	items.clear()
	items.append_array(out)


## Removes and returns the stack at [param index].
func remove_at(index: int) -> Dictionary:
	if index < 0 or index >= items.size():
		return {}
	var it: Dictionary = items[index]
	items.remove_at(index)
	return it


## Removes the given instance (by identity). Returns true when found.
func remove(it: Dictionary) -> bool:
	for i in items.size():
		if is_same(items[i], it):
			items.remove_at(i)
			return true
	return false


## Splits [param count] units off the stack at [param index] and returns them.
func split(index: int, count: int) -> Dictionary:
	var it: Dictionary = items[index]
	var n := int(it.get("n", 1))
	if count >= n:
		return remove_at(index)
	it["n"] = n - count
	var part := it.duplicate(true)
	part["n"] = count
	return part


## Units of [param id]. With [param whole_only], partly used or partly
## filled ones do not count (see [method Items.is_whole]).
func count_of(id: String, whole_only: bool = false) -> int:
	var n := 0
	for it in items:
		if it["id"] == id and (not whole_only or Items.is_whole(it)):
			n += int(it.get("n", 1))
	return n


func find(id: String) -> Dictionary:
	for it in items:
		if it["id"] == id:
			return it
	return {}


## First item with [param tag] whose condition is above zero.
func find_tag(tag: String) -> Dictionary:
	for it in items:
		if Data.item_has_tag(str(it["id"]), tag) and float(it.get("c", 1.0)) > 0.0:
			return it
	return {}


func count_tag(tag: String) -> int:
	var n := 0
	for it in items:
		if Data.item_has_tag(str(it["id"]), tag):
			n += int(it.get("n", 1))
	return n


## Consumes up to [param count] units of [param id]. Returns how many were removed.
func take(id: String, count: int, whole_only: bool = false) -> int:
	var taken := 0
	var i := items.size() - 1
	while i >= 0 and taken < count:
		var it: Dictionary = items[i]
		if it["id"] == id and (not whole_only or Items.is_whole(it)):
			var n := int(it.get("n", 1))
			var use := mini(n, count - taken)
			taken += use
			if use >= n:
				items.remove_at(i)
			else:
				it["n"] = n - use
		i -= 1
	return taken


## Consumes up to [param count] units of any item with [param tag].
func take_tag(tag: String, count: int) -> int:
	var taken := 0
	var i := items.size() - 1
	while i >= 0 and taken < count:
		var it: Dictionary = items[i]
		if Data.item_has_tag(str(it["id"]), tag):
			var n := int(it.get("n", 1))
			var use := mini(n, count - taken)
			taken += use
			if use >= n:
				items.remove_at(i)
			else:
				it["n"] = n - use
		i -= 1
	return taken
